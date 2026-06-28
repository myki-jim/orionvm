import Foundation

struct VMConfiguration: Codable, Hashable {
    var id = UUID()
    var name: String
    var os: String
    var memorySizeMB: UInt64 = 512
    var cpuCount: Int = 1
    var diskImagePath: String? = nil
    var kernelPath: String? = nil
    var initrdPath: String? = nil
    var cmdline: String = "console=ttyAMA0"
    var displayMode: VMDisplayMode = .serial
    var enableSSHPortForwarding: Bool = true
    var hostSSHPort: Int = 2222
}

enum VMDisplayMode: Codable, Equatable, Hashable {
    case serial
    case vnc(port: Int)

    private enum CodingKeys: String, CodingKey {
        case type, port
    }

    private enum ModeType: String, Codable {
        case serial, vnc
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .serial:
            try container.encode(ModeType.serial, forKey: .type)
        case .vnc(let port):
            try container.encode(ModeType.vnc, forKey: .type)
            try container.encode(port, forKey: .port)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(ModeType.self, forKey: .type)
        switch type {
        case .serial:
            self = .serial
        case .vnc:
            let port = (try? container.decode(Int.self, forKey: .port)) ?? 5900
            self = .vnc(port: port)
        }
    }
}
