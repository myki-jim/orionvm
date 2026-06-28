import Foundation
import OSLog

#if os(macOS)
final class QEMUBackend: HypervisorBackend {
    let configuration: VMConfiguration
    private var process: Process?
    private var stdoutPipe: Pipe?
    private var stdinPipe: Pipe?
    private let logger = Logger(subsystem: "com.nexos.orionvm", category: "QEMU")

    private var outputContinuation: AsyncStream<String>.Continuation?
    let outputStream: AsyncStream<String>

    var isRunning: Bool {
        process?.isRunning ?? false
    }

    init(configuration: VMConfiguration) {
        self.configuration = configuration
        var continuation: AsyncStream<String>.Continuation!
        self.outputStream = AsyncStream { cont in
            continuation = cont
        }
        self.outputContinuation = continuation
    }

    func start() async throws {
        guard !isRunning else { return }

        let qemuPath: String
        if let bundled = Bundle.main.path(forResource: "qemu-system-aarch64", ofType: nil) {
            qemuPath = bundled
        } else if FileManager.default.fileExists(atPath: "/opt/homebrew/bin/qemu-system-aarch64") {
            qemuPath = "/opt/homebrew/bin/qemu-system-aarch64"
        } else {
            qemuPath = "/usr/local/bin/qemu-system-aarch64"
        }

        if let disk = configuration.diskImagePath {
            guard FileManager.default.fileExists(atPath: disk) else {
                logger.error("Disk image not found at \(disk)")
                throw BackendError.fileNotFound(path: disk)
            }
        }
        if let kernel = configuration.kernelPath {
            guard FileManager.default.fileExists(atPath: kernel) else {
                logger.error("Kernel not found at \(kernel)")
                throw BackendError.fileNotFound(path: kernel)
            }
        }
        if let initrd = configuration.initrdPath {
            guard FileManager.default.fileExists(atPath: initrd) else {
                logger.error("Initrd not found at \(initrd)")
                throw BackendError.fileNotFound(path: initrd)
            }
        }

        var args = [
            qemuPath,
            "-M", "virt",
            "-cpu", "cortex-a57",
            "-smp", "\(configuration.cpuCount)",
            "-m", "\(configuration.memorySizeMB)",
            "-nographic",
            "-monitor", "none",
            "-serial", "stdio"
        ]

        if let disk = configuration.diskImagePath {
            args.append(contentsOf: [
                "-drive", "file=\(disk),if=virtio,format=qcow2"
            ])
        }

        if let kernel = configuration.kernelPath {
            args.append(contentsOf: ["-kernel", kernel])
        }
        if let initrd = configuration.initrdPath {
            args.append(contentsOf: ["-initrd", initrd])
        }
        args.append(contentsOf: ["-append", configuration.cmdline])

        if configuration.enableSSHPortForwarding {
            args.append(contentsOf: [
                "-netdev", "user,id=net0,hostfwd=tcp::\(configuration.hostSSHPort)-:22",
                "-device", "virtio-net-pci,netdev=net0"
            ])
        } else {
            args.append(contentsOf: [
                "-netdev", "user,id=net0",
                "-device", "virtio-net-pci,netdev=net0"
            ])
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: qemuPath)
        process.arguments = Array(args.dropFirst())
        process.qualityOfService = .userInitiated

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stdoutPipe
        self.stdoutPipe = stdoutPipe

        let stdinPipe = Pipe()
        process.standardInput = stdinPipe
        self.stdinPipe = stdinPipe

        Task {
            for try await line in stdoutPipe.fileHandleForReading.bytes.lines {
                outputContinuation?.yield(line)
            }
            outputContinuation?.finish()
            logger.info("QEMU stdout stream closed")
        }

        try process.run()
        self.process = process
        logger.info("QEMU started for VM: \(self.configuration.name)")
    }

    func sendInput(_ text: String) {
        guard let stdinPipe = stdinPipe else { return }
        if let data = text.data(using: .utf8) {
            stdinPipe.fileHandleForWriting.write(data)
        }
    }

    func stop() async throws {
        guard let process = process, process.isRunning else { return }
        process.terminate()
        self.process = nil
        outputContinuation?.finish()
        logger.info("QEMU stopped for VM: \(self.configuration.name)")
    }

    func pause() async throws {
        logger.warning("pause() not yet implemented")
    }

    func resume() async throws {
        logger.warning("resume() not yet implemented")
    }

    enum BackendError: Error {
        case fileNotFound(path: String)
    }
}
#else
// iOS/iPadOS: embedded QEMU via static library, serial I/O over socketpair
import Darwin

final class QEMUBackend: HypervisorBackend {
    let configuration: VMConfiguration
    private let logger = Logger(subsystem: "com.nexos.orionvm", category: "QEMU")

    var isRunning: Bool { qemu_wrapper_is_running() }

    let outputStream: AsyncStream<String>
    private var outputContinuation: AsyncStream<String>.Continuation?
    private var ioTask: Task<Void, Never>?
    private var qemuThread: pthread_t?
    private var serialFD: Int32 = -1
    private var isStopping = false
    var terminalSession: TerminalSession?

    init(configuration: VMConfiguration) {
        self.configuration = configuration
        var continuation: AsyncStream<String>.Continuation!
        self.outputStream = AsyncStream { cont in
            continuation = cont
        }
        self.outputContinuation = continuation
    }

    func start() async throws {
        guard !qemu_wrapper_is_running() else {
            logger.error("QEMU is already running, cannot start another instance")
            throw BackendError.internalError("A VM is already running. Please stop it first.")
        }
        guard !qemu_wrapper_was_initialized() else {
            logger.error("QEMU was already initialized this session — restart app to run a new VM")
            throw BackendError.internalError("QEMU already ran once. Kill the app from app switcher and relaunch to start a new VM.")
        }

        // Create socketpair for serial I/O with QEMU
        var fds: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0 else {
            logger.error("socketpair failed: \(errno)")
            throw BackendError.internalError("Failed to create serial socket")
        }
        let qemuFD = fds[0]
        serialFD = fds[1]

        // Build QEMU arguments
        var args: [String] = [
            "qemu-system-aarch64",
            "-M", "virt",
            "-cpu", "cortex-a57",
            "-smp", "\(configuration.cpuCount)",
            "-m", "\(configuration.memorySizeMB)",
            "-nographic",
            "-monitor", "none",
            "-no-reboot",
            "-serial", "chardev:serial0",
            "-chardev", "socket,id=serial0,fd=\(qemuFD)",
        ]

        if let disk = configuration.diskImagePath {
            args.append(contentsOf: ["-drive", "file=\(disk),if=virtio,format=qcow2"])
        }
        if let kernel = configuration.kernelPath {
            args.append(contentsOf: ["-kernel", kernel])
        }
        if let initrd = configuration.initrdPath {
            args.append(contentsOf: ["-initrd", initrd])
        }
        args.append(contentsOf: ["-append", configuration.cmdline])

        // Networking disabled: SLIRP user-mode backend not compiled into iOS QEMU build.
        // TODO: compile libslirp for iOS to re-enable -netdev user.
        args.append(contentsOf: ["-nic", "none"])

        // Build stable C argv wrapped in a class.  The pthread callback is a C
        // function pointer that cannot capture, so everything is packed into
        // a single heap object passed via the pthread arg.
        guard let arg = QemuThreadArg(args: args, qemuFD: qemuFD) else {
            close(qemuFD)
            close(serialFD)
            serialFD = -1
            throw BackendError.internalError("Failed to allocate QEMU arguments")
        }
        let ctxPtr = Unmanaged.passRetained(arg).toOpaque()

        var thread: pthread_t?
        let result = pthread_create(&thread, nil, { p in
            let arg = Unmanaged<QemuThreadArg>.fromOpaque(p).takeRetainedValue()
            qemu_wrapper_run(arg.argc, arg.argv)
            close(arg.qemuFD)
            return nil
        }, ctxPtr)

        guard result == 0 else {
            Unmanaged<QemuThreadArg>.fromOpaque(ctxPtr).release()
            close(qemuFD)
            close(serialFD)
            serialFD = -1
            logger.error("pthread_create failed: \(result)")
            throw BackendError.internalError("Failed to create QEMU thread")
        }
        qemuThread = thread

        // Read serial output on a DETACHED task — must not run on @MainActor
        // because read() blocks until data arrives.
        let fd = serialFD
        let continuation = outputContinuation
        ioTask = Task.detached {
            var buffer = [UInt8](repeating: 0, count: 4096)
            while !Task.isCancelled {
                let n = read(fd, &buffer, buffer.count)
                if n <= 0 { break }
                let text = String(decoding: buffer[0..<n], as: UTF8.self)
                continuation?.yield(text)
            }
            continuation?.finish()
        }

        logger.info("QEMU started for VM: \(self.configuration.name)")
    }

    func sendInput(_ text: String) {
        guard serialFD >= 0 else { return }
        if let data = text.data(using: .utf8) {
            _ = data.withUnsafeBytes { ptr in
                write(serialFD, ptr.baseAddress, data.count)
            }
        }
    }

    func stop() async throws {
        guard !isStopping else { return }
        isStopping = true
        defer { isStopping = false }

        terminalSession?.shutdown()
        terminalSession = nil

        // Shutdown cascade: try SysRq first (kernel-level, most reliable),
        // then busybox commands as fallback.
        // With -no-reboot, guest reboot causes QEMU to exit.
        sendInput("echo b > /proc/sysrq-trigger\n")
        try? await Task.sleep(nanoseconds: 200_000_000)
        sendInput("reboot -f\n")
        try? await Task.sleep(nanoseconds: 200_000_000)
        sendInput("poweroff -f\n")
        try? await Task.sleep(nanoseconds: 200_000_000)
        sendInput("halt -f\n")

        qemu_wrapper_stop()
        // Wait for QEMU to exit
        for i in 0..<80 {
            if !qemu_wrapper_is_running() { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
            // Close serial after 5s to trigger EOF
            if i == 50 && serialFD >= 0 {
                close(serialFD)
                serialFD = -1
            }
        }
        if qemu_wrapper_is_running() {
            logger.error("QEMU did not shut down. App restart required to run a new VM.")
        } else {
            logger.info("QEMU stopped for VM: \(self.configuration.name)")
        }

        ioTask?.cancel()
        if serialFD >= 0 {
            close(serialFD)
            serialFD = -1
        }
    }

    func pause() async throws {
        logger.warning("pause() not yet implemented on iOS")
    }

    func resume() async throws {
        logger.warning("resume() not yet implemented on iOS")
    }

    enum BackendError: Error {
        case internalError(String)
    }
}

// Heap-allocated context for the QEMU pthread.  argv is a plain C char** so
// the pthread callback (a C function pointer that cannot capture) gets everything
// through a single pointer dereference.
private final class QemuThreadArg {
    let argc: Int32
    let qemuFD: Int32
    let argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
    private let cargs: [UnsafeMutablePointer<CChar>?]

    init?(args: [String], qemuFD: Int32) {
        self.qemuFD = qemuFD
        self.cargs = args.map { strdup($0) }
        self.argc = Int32(cargs.count)
        // Allocate stable C array that lives as long as self
        self.argv = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: cargs.count + 1)
        for i in 0..<cargs.count {
            self.argv[i] = cargs[i]
        }
        self.argv[cargs.count] = nil
    }

    deinit {
        for i in 0..<cargs.count { free(cargs[i]) }
        argv.deallocate()
    }
}
#endif

// MARK: - Navigation support

extension QEMUBackend: Identifiable, Hashable {
    public var id: ObjectIdentifier { ObjectIdentifier(self) }
    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
    public static func == (lhs: QEMUBackend, rhs: QEMUBackend) -> Bool { lhs.id == rhs.id }
}
