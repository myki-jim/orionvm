import SwiftUI
import Observation
import OSLog

@Observable
final class VMListViewModel {
    var vms: [VirtualMachine] = []
    private var activeBackends: [UUID: HypervisorBackend] = [:]
    private let logger = Logger(subsystem: "com.nexos.orionvm", category: "ViewModel")
    private let diskManager = DiskManager()
    private let persistence = PersistenceManager.shared

    init() {
        if persistence.vmsFileExists() {
            vms = (try? persistence.loadVMs()) ?? []
        }
        if vms.isEmpty {
            seedDefaultVM()
        }
    }

    // MARK: - Persistence

    private func save() {
        try? persistence.saveVMs(vms)
    }

    // MARK: - Seed

    private func seedDefaultVM() {
        let kernelPath = Bundle.main.path(forResource: "vmlinuz-virt", ofType: nil) ?? ""
        let initrdPath = Bundle.main.path(forResource: "initramfs-virt", ofType: nil) ?? ""

        let config = VMConfiguration(
            name: "Alpine Linux (test)",
            os: "Alpine",
            memorySizeMB: 512,
            cpuCount: 1,
            diskImagePath: nil,
            kernelPath: kernelPath,
            initrdPath: initrdPath,
            cmdline: "console=ttyAMA0",
            displayMode: .serial,
            enableSSHPortForwarding: true,
            hostSSHPort: 2222
        )
        let alpineVM = VirtualMachine(name: "Alpine Linux (test)", os: "Alpine", state: .stopped, configuration: config)
        vms.append(alpineVM)
        save()
    }

    // MARK: - VM lifecycle

    var runningVMCount: Int {
        vms.filter { $0.state == .running }.count
    }

    func start(_ vm: VirtualMachine) -> QEMUBackend? {
        guard let config = vm.configuration else {
            logger.error("No configuration for VM \(vm.name)")
            return nil
        }

        let backend = QEMUBackend(configuration: config)
        activeBackends[vm.id] = backend
        if let index = vms.firstIndex(where: { $0.id == vm.id }) {
            vms[index].state = .running
            save()
        }

        Task {
            do {
                try await backend.start()
            } catch {
                logger.error("Failed to start VM: \(error.localizedDescription)")
                await MainActor.run {
                    if let index = vms.firstIndex(where: { $0.id == vm.id }) {
                        vms[index].state = .stopped
                        save()
                    }
                    activeBackends.removeValue(forKey: vm.id)
                }
            }
        }
        return backend
    }

    func stopVM(for backend: HypervisorBackend) {
        guard let vm = vms.first(where: { activeBackends[$0.id] === backend }) else { return }
        Task {
            try? await backend.stop()
            await MainActor.run {
                if backend.isRunning {
                    logger.warning("VM \(vm.name) did not shut down cleanly — state unchanged")
                } else {
                    if let index = vms.firstIndex(where: { $0.id == vm.id }) {
                        vms[index].state = .stopped
                        save()
                    }
                    activeBackends.removeValue(forKey: vm.id)
                }
            }
        }
    }

    func delete(_ vm: VirtualMachine) {
        if let backend = activeBackends[vm.id] {
            Task {
                try? await backend.stop()
                activeBackends.removeValue(forKey: vm.id)
            }
        }
        vms.removeAll { $0.id == vm.id }
        save()
    }

    func addVM(name: String, os: String) {
        let diskDir = documentsDirectory.appendingPathComponent("Disks")
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
        let diskName = "\(UUID().uuidString).qcow2"
        let diskPath = diskDir.appendingPathComponent(diskName).path

        Task {
            do {
                try await diskManager.createDisk(at: diskPath, sizeGB: 5)
                let config = VMConfiguration(name: name, os: os, diskImagePath: diskPath)
                let newVM = VirtualMachine(name: name, os: os, state: .stopped, configuration: config)
                await MainActor.run {
                    self.vms.append(newVM)
                    self.save()
                }
            } catch {
                logger.error("Failed to create disk: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Configuration editing

    func updateConfiguration(for vm: VirtualMachine, config: VMConfiguration) {
        if let index = vms.firstIndex(where: { $0.id == vm.id }) {
            vms[index].configuration = config
            vms[index].name = config.name
            vms[index].os = config.os
            save()
        }
    }

    // MARK: - Disk size query

    func diskSizeMB(for vm: VirtualMachine) -> UInt64? {
        guard let path = vm.configuration?.diskImagePath,
              FileManager.default.fileExists(atPath: path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? UInt64 else {
            return nil
        }
        return size / 1_048_576
    }

    // MARK: - Helpers

    func backend(for vm: VirtualMachine) -> HypervisorBackend? {
        return activeBackends[vm.id]
    }

    var totalVMMemoryMB: UInt64 {
        vms.filter { $0.state == .running }
           .compactMap { $0.configuration?.memorySizeMB }
           .reduce(0, +)
    }

    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
}
