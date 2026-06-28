import Foundation
import OSLog

final class DiskManager {
    private let logger = Logger(subsystem: "com.nexos.orionvm", category: "Disk")
    private let qemuImgPath: String

    init() {
        // 优先从 Bundle 获取，否则从 PATH
        if let bundled = Bundle.main.path(forResource: "qemu-img", ofType: nil) {
            qemuImgPath = bundled
        } else if FileManager.default.fileExists(atPath: "/opt/homebrew/bin/qemu-img") {
            qemuImgPath = "/opt/homebrew/bin/qemu-img"
        } else {
            qemuImgPath = "/usr/local/bin/qemu-img"
        }
    }

    #if os(macOS)
    // 创建一个空白 qcow2 磁盘
    func createDisk(at path: String, sizeGB: Int = 10) async throws {
        let size = "\(sizeGB)G"
        let args = ["create", "-f", "qcow2", path, size]

        let process = Process()
        process.executableURL = URL(fileURLWithPath: qemuImgPath)
        process.arguments = args
        process.qualityOfService = .utility

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = outputPipe

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let output = String(data: outputPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    let error = NSError(domain: "DiskManager", code: Int(proc.terminationStatus),
                                        userInfo: [NSLocalizedDescriptionKey: "qemu-img failed: \(output)"])
                    continuation.resume(throwing: error)
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // 从原始镜像复制并 resize
    func clone(from source: String, to destination: String, targetSizeGB: Int? = nil) async throws {
        try FileManager.default.copyItem(atPath: source, toPath: destination)
        if let size = targetSizeGB {
            let args = ["resize", "-f", "qcow2", destination, "\(size)G"]
            try await runQemuImg(args: args)
        }
    }

    private func runQemuImg(args: [String]) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: qemuImgPath)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 { cont.resume() }
                else {
                    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    cont.resume(throwing: NSError(domain: "DiskManager", code: Int(proc.terminationStatus),
                                                  userInfo: [NSLocalizedDescriptionKey: out]))
                }
            }
            do { try process.run() } catch { cont.resume(throwing: error) }
        }
    }
    #else
    // iOS/iPadOS: 创建一个空占位文件模拟磁盘
    func createDisk(at path: String, sizeGB: Int = 10) async throws {
        let sizeBytes = Int64(sizeGB) * 1_073_741_824
        guard FileManager.default.createFile(atPath: path, contents: nil) else {
            throw NSError(domain: "DiskManager", code: 1,
                         userInfo: [NSLocalizedDescriptionKey: "Failed to create placeholder disk"])
        }
        let fh = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        try fh.truncate(atOffset: UInt64(sizeBytes))
        try fh.close()
        logger.info("Created placeholder disk (\(sizeGB)GB) at \(path)")
    }

    func clone(from source: String, to destination: String, targetSizeGB: Int? = nil) async throws {
        try FileManager.default.copyItem(atPath: source, toPath: destination)
        if let size = targetSizeGB {
            let sizeBytes = Int64(size) * 1_073_741_824
            let fh = try FileHandle(forWritingTo: URL(fileURLWithPath: destination))
            try fh.truncate(atOffset: UInt64(sizeBytes))
            try fh.close()
        }
    }
    #endif
}
