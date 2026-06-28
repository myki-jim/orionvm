import SwiftUI
import UniformTypeIdentifiers

struct ImagesView: View {
    @State private var downloadManager = ImageDownloadManager()
    @State private var showingFileImporter = false
    @State private var showingURLSheet = false
    @State private var configURL = ""

    var body: some View {
        NavigationStack {
            List {
                builtinSection
                remoteSection
                userSection
                configSection
            }
            .navigationTitle("镜像")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showingFileImporter = true } label: {
                            Label("导入本地文件", systemImage: "doc.badge.plus")
                        }
                        Button { showingURLSheet = true } label: {
                            Label("设置远程源", systemImage: "link")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [.data, UTType(filenameExtension: "qcow2") ?? .data, UTType(filenameExtension: "img") ?? .data, UTType(filenameExtension: "iso") ?? .data, UTType(filenameExtension: "vmlinuz") ?? .data, UTType(filenameExtension: "initrd") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    downloadManager.addUserImage(from: url)
                }
            }
            .sheet(isPresented: $showingURLSheet) {
                remoteURLSheet
            }
        }
    }

    // MARK: - Built-in section (non-deletable)

    private var builtinSection: some View {
        let builtins = downloadManager.catalogImages.filter(\.builtin)
        guard !builtins.isEmpty else { return AnyView(EmptyView()) }
        return AnyView(
            Section {
                ForEach(builtins) { image in
                    CatalogImageRow(
                        image: image,
                        state: downloadManager.state(for: image.id),
                        onDownload: { downloadManager.startDownload(for: image.id) },
                        onCancel: { downloadManager.cancelDownload(for: image.id) }
                    )
                }
            } header: {
                Label("内置镜像 (不可删除)", systemImage: "lock.shield")
            }
        )
    }

    // MARK: - Remote section (from config URL)

    private var remoteSection: some View {
        let remotes = downloadManager.catalogImages.filter { !$0.builtin && !$0.id.hasPrefix("user-") }
        guard !remotes.isEmpty else { return AnyView(EmptyView()) }
        return AnyView(
            Section {
                ForEach(remotes) { image in
                    CatalogImageRow(
                        image: image,
                        state: downloadManager.state(for: image.id),
                        onDownload: { downloadManager.startDownload(for: image.id) },
                        onCancel: { downloadManager.cancelDownload(for: image.id) }
                    )
                }
            } header: {
                HStack {
                    Label("远程镜像", systemImage: "cloud")
                    Spacer()
                    if let last = downloadManager.lastCatalogUpdate {
                        Text("更新于 \(last.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                if downloadManager.catalogFetchError != nil {
                    Text("拉取失败，使用已缓存数据")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        )
    }

    // MARK: - User-imported section (deletable)

    private var userSection: some View {
        let userImages = downloadManager.catalogImages.filter { $0.id.hasPrefix("user-") }
        guard !userImages.isEmpty else { return AnyView(EmptyView()) }
        return AnyView(
            Section("本地导入") {
                ForEach(userImages) { image in
                    CatalogImageRow(
                        image: image,
                        state: downloadManager.state(for: image.id),
                        onDownload: {},
                        onCancel: {}
                    )
                }
                .onDelete { offsets in
                    for idx in offsets {
                        downloadManager.removeUserImage(id: userImages[idx].id)
                    }
                }
            }
        )
    }

    // MARK: - Config section

    private var configSection: some View {
        Section {
            Button {
                showingURLSheet = true
            } label: {
                HStack {
                    Label("远程配置源", systemImage: "link")
                    Spacer()
                    if downloadManager.remoteURL.isEmpty {
                        Text("未设置")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("已配置")
                            .foregroundStyle(.green)
                    }
                }
            }

            if !downloadManager.remoteURL.isEmpty {
                Button {
                    Task { await downloadManager.fetchRemoteCatalog() }
                } label: {
                    HStack {
                        Label("刷新镜像目录", systemImage: "arrow.triangle.2.circlepath")
                        if downloadManager.isFetchingCatalog {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(downloadManager.isFetchingCatalog)

                Button("重置为内置镜像", role: .destructive) {
                    downloadManager.resetCatalog()
                }
            }
        } header: {
            Text("设置")
        }
    }

    // MARK: - Remote URL sheet

    private var remoteURLSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://.../images.json", text: $configURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                } header: {
                    Text("配置文件 URL")
                } footer: {
                    Text("将镜像目录配置文件托管在 GitHub 或对象存储上，通过 URL 分发。格式为 JSON。")
                }

                Section {
                    Button("保存并拉取") {
                        downloadManager.remoteURL = configURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        showingURLSheet = false
                        Task { await downloadManager.fetchRemoteCatalog() }
                    }
                    .disabled(configURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("远程配置源")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingURLSheet = false }
                }
            }
            .onAppear {
                configURL = downloadManager.remoteURL
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Catalog image row

struct CatalogImageRow: View {
    let image: CatalogImage
    let state: ImageDownloadState
    let onDownload: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: image.type.iconName)
                .font(.title3)
                .foregroundStyle(image.builtin ? .blue : .orange)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(image.name)
                    .font(.subheadline)
                HStack(spacing: 6) {
                    Text(image.os)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(image.version)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TypeBadge(type: image.type)
                    Text(image.sizeDisplay)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                }
                if let desc = image.description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            downloadControl
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var downloadControl: some View {
        switch state {
        case .notDownloaded:
            if !image.url.isEmpty {
                Button("下载") { onDownload() }
                    .buttonStyle(.bordered)
            } else {
                Text("无源")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .downloading(let progress):
            VStack(spacing: 2) {
                ProgressView(value: progress)
                    .frame(width: 60)
                Button("取消") { onCancel() }
                    .font(.caption2)
                    .foregroundStyle(.red)
            }

        case .downloaded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.title3)

        case .failed(let message):
            VStack(spacing: 2) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                Button("重试") { onDownload() }
                    .font(.caption2)
            }
        }
    }
}

// MARK: - Type badge

struct TypeBadge: View {
    let type: ImageType

    var body: some View {
        Text(type.displayName)
            .font(.caption2)
            .foregroundStyle(type.color)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(type.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
    }
}

private extension ImageType {
    var iconName: String {
        switch self {
        case .iso: return "opticaldisc"
        case .kernel: return "gearshape"
        case .initrd: return "archivebox"
        case .disk: return "internaldrive"
        }
    }

    var color: Color {
        switch self {
        case .iso: return .blue
        case .kernel: return .purple
        case .initrd: return .orange
        case .disk: return .green
        }
    }
}

// MARK: - Preview

#Preview {
    ImagesView()
}
