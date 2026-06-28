import Foundation
import Observation
import OSLog

@Observable
final class ImageDownloadManager {
    private(set) var catalogImages: [CatalogImage] = CatalogImage.builtInCatalog
    private(set) var downloadStates: [String: ImageDownloadState] = [:]
    private var activeTasks: [String: Task<Void, Never>] = [:]
    private var urlObservations: [String: NSKeyValueObservation] = [:]

    var remoteURL: String {
        get { UserDefaults.standard.string(forKey: "imageCatalogURL") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "imageCatalogURL") }
    }
    var isFetchingCatalog = false
    var catalogFetchError: String?
    var lastCatalogUpdate: Date?

    private let logger = Logger(subsystem: "com.nexos.orionvm", category: "ImageDownload")
    private let persistence = PersistenceManager.shared
    private let imagesDir: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        imagesDir = docs.appendingPathComponent("Images")
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)

        loadDownloadStates()
    }

    // MARK: - Catalog management

    func image(for id: String) -> CatalogImage? {
        catalogImages.first { $0.id == id }
    }

    func isBuiltin(_ id: String) -> Bool {
        CatalogImage.builtInCatalog.contains { $0.id == id }
    }

    /// Fetch remote catalog and merge with built-in.
    /// Built-in entries take precedence for the same id.
    func fetchRemoteCatalog() async {
        guard !remoteURL.isEmpty, let url = URL(string: remoteURL) else {
            catalogFetchError = "请先设置远程配置 URL"
            return
        }

        isFetchingCatalog = true
        catalogFetchError = nil

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let remote = try JSONDecoder().decode(RemoteCatalog.self, from: data)

            var merged: [CatalogImage] = CatalogImage.builtInCatalog
            let builtinIDs = Set(merged.map(\.id))

            for var image in remote.images where !builtinIDs.contains(image.id) {
                image.builtin = false
                merged.append(image)
            }

            await MainActor.run {
                self.catalogImages = merged
                self.isFetchingCatalog = false
                self.lastCatalogUpdate = Date()
                self.logger.info("Catalog updated: \(merged.count) images (built-in + remote)")
            }
        } catch {
            await MainActor.run {
                self.catalogFetchError = error.localizedDescription
                self.isFetchingCatalog = false
                self.logger.error("Failed to fetch catalog: \(error.localizedDescription)")
            }
        }
    }

    /// Reset catalog to built-in only
    func resetCatalog() {
        catalogImages = CatalogImage.builtInCatalog
        catalogFetchError = nil
        lastCatalogUpdate = nil
    }

    // MARK: - Download

    func state(for imageID: String) -> ImageDownloadState {
        downloadStates[imageID] ?? .notDownloaded
    }

    func localPath(for imageID: String) -> String? {
        if case .downloaded(let path) = downloadStates[imageID] {
            return path
        }
        return nil
    }

    func startDownload(for imageID: String) {
        guard let image = image(for: imageID),
              case .notDownloaded = downloadStates[imageID] ?? .notDownloaded,
              activeTasks[imageID] == nil else {
            return
        }

        guard let url = URL(string: image.url) else {
            downloadStates[imageID] = .failed(message: "无效的 URL")
            return
        }

        downloadStates[imageID] = .downloading(progress: 0)

        let task = Task {
            do {
                let (tempURL, _) = try await URLSession.shared.download(from: url, progress: { [weak self] fraction in
                    Task { @MainActor in
                        self?.downloadStates[imageID] = .downloading(progress: fraction)
                    }
                })

                let filename = "\(imageID).\(image.type.rawValue)"
                let destURL = imagesDir.appendingPathComponent(filename)
                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: tempURL, to: destURL)

                await MainActor.run {
                    self.downloadStates[imageID] = .downloaded(localPath: destURL.path)
                    self.activeTasks[imageID] = nil
                    self.saveDownloadStates()
                    self.logger.info("Downloaded \(imageID) to \(destURL.path)")
                }
            } catch {
                await MainActor.run {
                    if !Task.isCancelled {
                        self.downloadStates[imageID] = .failed(message: error.localizedDescription)
                    }
                    self.activeTasks[imageID] = nil
                    self.logger.error("Download failed for \(imageID): \(error.localizedDescription)")
                }
            }
        }
        activeTasks[imageID] = task
    }

    func cancelDownload(for imageID: String) {
        activeTasks[imageID]?.cancel()
        activeTasks[imageID] = nil
        if case .downloading = downloadStates[imageID] {
            downloadStates[imageID] = .notDownloaded
        }
    }

    func deleteDownload(for imageID: String) {
        guard !isBuiltin(imageID) else { return }
        if case .downloaded(let path) = downloadStates[imageID] {
            try? FileManager.default.removeItem(atPath: path)
        }
        downloadStates[imageID] = .notDownloaded
        saveDownloadStates()
    }

    // MARK: - User-imported images

    func addUserImage(from sourceURL: URL) {
        guard sourceURL.startAccessingSecurityScopedResource() else { return }
        defer { sourceURL.stopAccessingSecurityScopedResource() }

        let filename = sourceURL.lastPathComponent
        let destURL = imagesDir.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: destURL)
        try? FileManager.default.copyItem(at: sourceURL, to: destURL)

        let attrs = (try? FileManager.default.attributesOfItem(atPath: destURL.path)) ?? [:]
        let size = (attrs[.size] as? UInt64) ?? 0

        let id = "user-\(UUID().uuidString.prefix(8))"
        let ext = sourceURL.pathExtension.lowercased()
        let type: ImageType = ext == "iso" ? .iso : ext == "qcow2" ? .disk : ext == "img" ? .disk : .iso

        let image = CatalogImage(
            id: id,
            name: filename,
            os: "自定义",
            version: "",
            arch: "aarch64",
            url: "",
            sizeBytes: size,
            type: type,
            builtin: false,
            description: "从本地导入"
        )

        catalogImages.append(image)
        downloadStates[id] = .downloaded(localPath: destURL.path)
        saveDownloadStates()
    }

    func removeUserImage(id: String) {
        guard !isBuiltin(id) else { return }
        if let path = localPath(for: id) {
            try? FileManager.default.removeItem(atPath: path)
        }
        downloadStates.removeValue(forKey: id)
        catalogImages.removeAll { $0.id == id }
        saveDownloadStates()
    }

    // MARK: - Persistence

    private func saveDownloadStates() {
        try? persistence.saveDownloadStates(downloadStates)
        let userImages = catalogImages.filter { !isBuiltin($0.id) }
        try? persistence.saveUserCatalogImages(userImages)
    }

    private func loadDownloadStates() {
        downloadStates = persistence.loadDownloadStates()
        var loadedIDs = Set(downloadStates.keys)

        // Add user images from persisted catalog
        let userImages = persistence.loadUserCatalogImages()
        for img in userImages where !loadedIDs.contains(img.id) {
            catalogImages.append(img)
            loadedIDs.insert(img.id)
        }
    }
}

// MARK: - URLSession download with progress

extension URLSession {
    func download(from url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> (URL, URLResponse) {
        let delegate = DownloadProgressDelegate(progress: progress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        return try await withCheckedThrowingContinuation { continuation in
            delegate.continuation = continuation
            let task = session.downloadTask(with: url)
            task.resume()
        }
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate {
    let progress: @Sendable (Double) -> Void
    var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var didResume = false

    init(progress: @escaping @Sendable (Double) -> Void) {
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard !didResume else { return }
        guard let response = downloadTask.response else {
            didResume = true
            continuation?.resume(throwing: URLError(.badServerResponse))
            return
        }
        didResume = true
        continuation?.resume(returning: (location, response))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !didResume, let error = error else { return }
        didResume = true
        continuation?.resume(throwing: error)
    }
}
