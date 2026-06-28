import Foundation

final class PersistenceManager {
    static let shared = PersistenceManager()

    private let fileManager = FileManager.default
    private var docsURL: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    // MARK: - VM persistence

    func saveVMs(_ vms: [VirtualMachine]) throws {
        try save(vms, to: "vms.json")
    }

    func loadVMs() throws -> [VirtualMachine] {
        let vms: [VirtualMachine] = try load(from: "vms.json")
        // QEMU processes don't survive app restart — reset any .running state
        return vms.map { vm in
            var vm = vm
            if vm.state == .running || vm.state == .paused {
                vm.state = .stopped
            }
            return vm
        }
    }

    func vmsFileExists() -> Bool {
        fileManager.fileExists(atPath: docsURL.appendingPathComponent("vms.json").path)
    }

    // MARK: - Image persistence

    func saveDownloadStates(_ states: [String: ImageDownloadState]) throws {
        let url = docsURL.appendingPathComponent("download_states.json")
        let data = try encoder.encode(states)
        try data.write(to: url, options: .atomic)
    }

    func loadDownloadStates() -> [String: ImageDownloadState] {
        let url = docsURL.appendingPathComponent("download_states.json")
        guard fileManager.fileExists(atPath: url.path) else { return [:] }
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? decoder.decode([String: ImageDownloadState].self, from: data)) ?? [:]
    }

    func saveUserCatalogImages(_ images: [CatalogImage]) throws {
        try save(images, to: "user_catalog.json")
    }

    func loadUserCatalogImages() -> [CatalogImage] {
        return (try? load(from: "user_catalog.json")) ?? []
    }

    // MARK: - Generic helpers

    private func save<T: Encodable>(_ items: T, to filename: String) throws {
        let url = docsURL.appendingPathComponent(filename)
        let data = try encoder.encode(items)
        try data.write(to: url, options: .atomic)
    }

    private func load<T: Decodable>(from filename: String) throws -> [T] {
        let url = docsURL.appendingPathComponent(filename)
        guard fileManager.fileExists(atPath: url.path) else {
            return []
        }
        let data = try Data(contentsOf: url)
        return try decoder.decode([T].self, from: data)
    }
}
