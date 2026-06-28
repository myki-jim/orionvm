import Foundation

// MARK: - Image catalog models (Tab 2)

enum ImageType: String, Codable, CaseIterable {
    case iso
    case kernel
    case initrd
    case disk

    var displayName: String {
        switch self {
        case .iso: return "ISO"
        case .kernel: return "Kernel"
        case .initrd: return "Initrd"
        case .disk: return "Disk"
        }
    }
}

struct CatalogImage: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var os: String
    var version: String
    var arch: String
    var url: String
    var sizeBytes: UInt64
    var sha256: String?
    var type: ImageType
    var builtin: Bool = false
    var description: String?

    var sizeDisplay: String {
        if sizeBytes >= 1_073_741_824 {
            return String(format: "%.1f GB", Double(sizeBytes) / 1_073_741_824)
        }
        if sizeBytes >= 1_048_576 {
            return String(format: "%.0f MB", Double(sizeBytes) / 1_048_576)
        }
        return "\(sizeBytes / 1024) KB"
    }
}

struct RemoteCatalog: Codable {
    var version: Int
    var updateURL: String?
    var images: [CatalogImage]
}

enum ImageDownloadState: Codable, Equatable {
    case notDownloaded
    case downloading(progress: Double)
    case downloaded(localPath: String)
    case failed(message: String)

    private enum CodingKeys: String, CodingKey {
        case state, progress, localPath, message
    }

    private enum State: String, Codable {
        case notDownloaded, downloading, downloaded, failed
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .notDownloaded:
            try container.encode(State.notDownloaded, forKey: .state)
        case .downloading(let progress):
            try container.encode(State.downloading, forKey: .state)
            try container.encode(progress, forKey: .progress)
        case .downloaded(let localPath):
            try container.encode(State.downloaded, forKey: .state)
            try container.encode(localPath, forKey: .localPath)
        case .failed(let message):
            try container.encode(State.failed, forKey: .state)
            try container.encode(message, forKey: .message)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let state = try container.decode(State.self, forKey: .state)
        switch state {
        case .notDownloaded:
            self = .notDownloaded
        case .downloading:
            let progress = (try? container.decode(Double.self, forKey: .progress)) ?? 0
            self = .downloading(progress: progress)
        case .downloaded:
            let path = try container.decode(String.self, forKey: .localPath)
            self = .downloaded(localPath: path)
        case .failed:
            let message = (try? container.decode(String.self, forKey: .message)) ?? "Unknown error"
            self = .failed(message: message)
        }
    }
}

// MARK: - Hardcoded built-in catalog

extension CatalogImage {
    static let builtInCatalog: [CatalogImage] = [
        CatalogImage(
            id: "alpine-3.21",
            name: "Alpine Linux 3.21",
            os: "Alpine",
            version: "3.21.0",
            arch: "aarch64",
            url: "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/alpine-virt-3.21.0-aarch64.iso",
            sizeBytes: 55_000_000,
            sha256: nil,
            type: .iso,
            builtin: true,
            description: "轻量级安全 Linux，仅 ~55MB"
        ),
        CatalogImage(
            id: "ubuntu-24.04-server",
            name: "Ubuntu Server 24.04",
            os: "Ubuntu",
            version: "24.04 LTS",
            arch: "aarch64",
            url: "https://cdimage.ubuntu.com/releases/24.04/release/ubuntu-24.04-live-server-arm64.iso",
            sizeBytes: 2_600_000_000,
            sha256: nil,
            type: .iso,
            builtin: true,
            description: "Ubuntu Server LTS，长期支持版本"
        ),
        CatalogImage(
            id: "debian-12",
            name: "Debian 12",
            os: "Debian",
            version: "12",
            arch: "aarch64",
            url: "https://cdimage.debian.org/debian-cd/current/arm64/iso-cd/debian-12.0.0-arm64-netinst.iso",
            sizeBytes: 650_000_000,
            sha256: nil,
            type: .iso,
            builtin: true,
            description: "Debian 稳定版，通用性强"
        ),
    ]
}

// MARK: - App template models (Tab 3)

enum TemplateCategory: String, CaseIterable, Codable {
    case container
    case webServer
    case database
    case development
    case other

    var displayName: String {
        switch self {
        case .container: return "容器"
        case .webServer: return "Web 服务器"
        case .database: return "数据库"
        case .development: return "开发环境"
        case .other: return "其他"
        }
    }

    var iconName: String {
        switch self {
        case .container: return "shippingbox"
        case .webServer: return "globe"
        case .database: return "cylinder"
        case .development: return "hammer"
        case .other: return "square.grid.2x2"
        }
    }
}

struct AppTemplate: Identifiable, Codable {
    var id = UUID()
    var name: String
    var description: String
    var iconName: String
    var category: TemplateCategory
    var requiresDiskSizeGB: Int
    var requiresMemoryMB: UInt64
    var isDeployed: Bool
}

extension AppTemplate {
    static let builtInTemplates: [AppTemplate] = [
        AppTemplate(
            name: "Docker",
            description: "容器运行时，支持一键部署容器化应用",
            iconName: "shippingbox",
            category: .container,
            requiresDiskSizeGB: 5,
            requiresMemoryMB: 1024,
            isDeployed: false
        ),
        AppTemplate(
            name: "Nginx",
            description: "轻量级 Web 服务器 / 反向代理",
            iconName: "globe",
            category: .webServer,
            requiresDiskSizeGB: 2,
            requiresMemoryMB: 256,
            isDeployed: false
        ),
        AppTemplate(
            name: "PostgreSQL",
            description: "开源关系型数据库",
            iconName: "cylinder",
            category: .database,
            requiresDiskSizeGB: 3,
            requiresMemoryMB: 512,
            isDeployed: false
        ),
        AppTemplate(
            name: "Redis",
            description: "高性能内存键值数据库",
            iconName: "memorychip",
            category: .database,
            requiresDiskSizeGB: 1,
            requiresMemoryMB: 256,
            isDeployed: false
        ),
        AppTemplate(
            name: "Node.js",
            description: "JavaScript 运行时开发环境",
            iconName: "hammer",
            category: .development,
            requiresDiskSizeGB: 3,
            requiresMemoryMB: 512,
            isDeployed: false
        ),
        AppTemplate(
            name: "Python",
            description: "Python 开发环境 + pip",
            iconName: "hammer",
            category: .development,
            requiresDiskSizeGB: 3,
            requiresMemoryMB: 512,
            isDeployed: false
        ),
    ]
}
