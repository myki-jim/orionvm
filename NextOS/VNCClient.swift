import Foundation
import Network
import OSLog

@MainActor
class VNCClient {
    private var connection: NWConnection?
    private let logger = Logger(subsystem: "com.nexos.orionvm", category: "VNC")
    private var frameBufferSize: (width: Int, height: Int) = (0, 0)
    private var pixelBuffer: [UInt8] = []

    // Metal 纹理更新的回调
    var onFrameUpdate: ((Data, Int, Int) -> Void)?

    func connect(host: String, port: UInt16) async throws {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(integerLiteral: port))
        connection = NWConnection(to: endpoint, using: .tcp)

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection?.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    cont.resume()
                case .failed(let error):
                    cont.resume(throwing: error)
                default:
                    break
                }
            }
            connection?.start(queue: .global())
        }

        // 接收服务器版本号
        try await performHandshake()
        Task { await receiveFrames() }
    }

    private func performHandshake() async throws {
        // 简化：读取 12 字节的 RFB 协议版本，回复相同版本
        let versionData = try await read(exactly: 12)
        // 回复
        try await send(data: versionData)

        // 接收安全类型（通常为 1，即无认证）
        let authCount = try await read(exactly: 1)[0]
        if authCount > 0 {
            _ = try await read(exactly: Int(authCount))
            // 选择类型 1（none）
            try await send(data: Data([1]))
        }

        // 接收安全结果
        let result = try await read(exactly: 4)
        guard result[3] == 0 else { throw VNCError.authFailed }

        // 发送 ClientInit（shared flag）
        try await send(data: Data([1]))

        // 接收 ServerInit
        let width = Int(try await read(exactly: 2).withUnsafeBytes { $0.load(as: UInt16.self) })
        let height = Int(try await read(exactly: 2).withUnsafeBytes { $0.load(as: UInt16.self) })
        _ = try await read(exactly: 16) // pixel format + name length
        frameBufferSize = (width, height)
        pixelBuffer = [UInt8](repeating: 0, count: width * height * 4) // RGBA
    }

    private func receiveFrames() async {
        do {
            while true {
                let msgType = try await read(exactly: 1)[0]
                switch msgType {
                case 0: // FramebufferUpdate
                    _ = try await read(exactly: 1) // padding
                    let numRects = Int(try await read(exactly: 2).withUnsafeBytes { $0.load(as: UInt16.self) })
                    for _ in 0..<numRects {
                        let x = Int(try await read(exactly: 2).withUnsafeBytes { $0.load(as: UInt16.self) })
                        let y = Int(try await read(exactly: 2).withUnsafeBytes { $0.load(as: UInt16.self) })
                        let w = Int(try await read(exactly: 2).withUnsafeBytes { $0.load(as: UInt16.self) })
                        let h = Int(try await read(exactly: 2).withUnsafeBytes { $0.load(as: UInt16.self) })
                        let encoding = Int(try await read(exactly: 4).withUnsafeBytes { $0.load(as: Int32.self) })

                        if encoding == 0 { // Raw
                            let pixelData = try await read(exactly: w * h * 4) // assuming 32-bit
                            // 更新像素缓冲（简单覆盖矩形）
                            for dy in 0..<h {
                                for dx in 0..<w {
                                    let srcIndex = (dy * w + dx) * 4
                                    let dstIndex = ((y + dy) * frameBufferSize.width + (x + dx)) * 4
                                    for c in 0..<3 { // RGB
                                        pixelBuffer[dstIndex + c] = pixelData[srcIndex + c]
                                    }
                                    // 默认 Alpha 255
                                    pixelBuffer[dstIndex + 3] = 255
                                }
                            }
                            onFrameUpdate?(Data(pixelBuffer), frameBufferSize.width, frameBufferSize.height)
                        } else {
                            // 跳过其他编码
                            _ = try await read(exactly: w * h * 4)
                        }
                    }
                default:
                    // 忽略其他消息
                    _ = try await read(exactly: 3)
                }
            }
        } catch {
            logger.error("VNC receive loop ended: \(error.localizedDescription)")
        }
    }

    private func read(exactly count: Int) async throws -> Data {
        var data = Data()
        var remaining = count
        while remaining > 0 {
            let chunk = try await receiveChunk(minLength: 1, maxLength: remaining)
            data.append(chunk)
            remaining -= chunk.count
        }
        return data
    }

    private func receiveChunk(minLength: Int, maxLength: Int) async throws -> Data {
        guard let connection = connection else { throw VNCError.connectionLost }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: minLength, maximumLength: maxLength) { content, _, isComplete, error in
                if let error = error {
                    cont.resume(throwing: error)
                } else if let content = content {
                    cont.resume(returning: content)
                } else {
                    cont.resume(throwing: VNCError.connectionLost)
                }
            }
        }
    }

    private func send(data: Data) async throws {
        guard let connection = connection else { throw VNCError.connectionLost }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error = error { cont.resume(throwing: error) }
                else { cont.resume() }
            })
        }
    }

    enum VNCError: Error {
        case connectionLost
        case authFailed
    }
}
