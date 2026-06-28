import SwiftUI
#if os(iOS)
import UIKit
import SwiftTerm
#endif

// MARK: - iOS Terminal Session (persists across navigation)

#if os(iOS)
final class TerminalSession: NSObject, SwiftTerm.TerminalViewDelegate {
    let terminalView: TerminalView
    private let backend: QEMUBackend
    private var readTask: Task<Void, Never>?

    init(backend: QEMUBackend) {
        self.backend = backend
        let font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        self.terminalView = TerminalView(frame: .zero, font: font)
        super.init()

        terminalView.terminalDelegate = self
        terminalView.nativeBackgroundColor = .black
        terminalView.nativeForegroundColor = .white
        terminalView.feed(text: "OrionVM Console\r\n==============\r\n\r\n")

        readTask = Task { [weak self] in
            guard let self else { return }
            for await chunk in backend.outputStream {
                await MainActor.run {
                    self.terminalView.feed(text: chunk)
                }
            }
        }
    }

    func shutdown() {
        readTask?.cancel()
        readTask = nil
    }

    // MARK: TerminalViewDelegate

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        if let text = String(bytes: data, encoding: .utf8) {
            backend.sendInput(text)
        }
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
    func bell(source: TerminalView) {}
    func clipboardCopy(source: TerminalView, content: Data) {
        UIPasteboard.general.setData(content, forPasteboardType: "public.utf8-plain-text")
    }
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

// MARK: - UIViewRepresentable

struct TerminalViewWrapper: UIViewRepresentable {
    let terminalView: TerminalView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.addSubview(terminalView)
        terminalView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            terminalView.topAnchor.constraint(equalTo: container.topAnchor),
            terminalView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            terminalView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            terminalView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        DispatchQueue.main.async {
            _ = self.terminalView.becomeFirstResponder()
        }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: Void) {
        if let tv = uiView.subviews.first as? TerminalView {
            tv.removeFromSuperview()
        }
    }
}
#endif

// MARK: - Terminal Console View

struct TerminalConsoleView: View {
    let backend: QEMUBackend
    var onStop: (() -> Void)?

    #if os(iOS)
    @State private var terminalView: TerminalView?
    #endif

    var body: some View {
        #if os(iOS)
        Group {
            if let tv = terminalView {
                TerminalViewWrapper(terminalView: tv)
                    .ignoresSafeArea(.container, edges: .bottom)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Starting terminal…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(backend.configuration.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Stop") {
                    backend.terminalSession?.shutdown()
                    backend.terminalSession = nil
                    onStop?()
                }
            }
        }
        .onAppear {
            if backend.terminalSession == nil {
                backend.terminalSession = TerminalSession(backend: backend)
            }
            terminalView = backend.terminalSession?.terminalView
        }
        #else
        LegacyConsoleView(backend: backend, onStop: onStop)
        #endif
    }
}

// MARK: - macOS fallback

#if !os(iOS)
struct LegacyConsoleView: View {
    let backend: QEMUBackend
    var onStop: (() -> Void)?
    @State private var displayText = ""
    @State private var inputText = ""
    @State private var hasOutput = false
    @State private var readTask: Task<Void, Never>?
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(displayText)
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                            .textSelection(.enabled)
                            .id("bottom")
                    }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: displayText) { _, _ in
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
                if !hasOutput {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Waiting for VM output…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.ultraThinMaterial)
                }
            }
            Divider()
            HStack(spacing: 4) {
                TextField("Type command…", text: $inputText)
                    .font(.system(.caption, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .focused($inputFocused)
                    .autocorrectionDisabled()
                    .onSubmit { sendCommand() }
                Button("Send") { sendCommand() }
                    .buttonStyle(.bordered)
            }
            .padding(8)
        }
        .navigationTitle("Console")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Stop") {
                    onStop?()
                }
            }
        }
        .onAppear {
            readTask = Task {
                for await line in backend.outputStream {
                    await MainActor.run {
                        hasOutput = true
                        displayText += line + "\n"
                    }
                }
            }
            inputFocused = true
        }
        .onDisappear {
            readTask?.cancel()
        }
    }

    private func sendCommand() {
        let cmd = inputText + "\n"
        backend.sendInput(cmd)
        displayText += cmd
        inputText = ""
    }
}
#endif
