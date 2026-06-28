import SwiftUI

struct SimpleConsoleView: View {
    let backend: QEMUBackend
    @State private var outputText = ""
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(outputText)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                        .id("bottom")
                }
                .defaultScrollAnchor(.bottom) // iOS 17+ 自动滚到底部
                .onAppear {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }

            Divider()

            HStack {
                TextField("Command…", text: .constant(""))
                    .disabled(true) // MVP 暂时禁用输入
                Button("Send") {
                    // 将来连接键盘输入用
                }
                .disabled(true)
            }
            .padding(8)
        }
        .navigationTitle("Console")
        .onAppear {
            task = Task {
                for await line in backend.outputStream {
                    await MainActor.run {
                        outputText += line + "\n"
                    }
                }
            }
        }
        .onDisappear {
            task?.cancel()
        }
        .toolbar {
            ToolbarItem {
                Button("Stop") {
                    Task { try? await backend.stop() }
                }
            }
        }
    }
}
