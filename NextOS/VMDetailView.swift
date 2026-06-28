import SwiftUI

struct VMDetailView: View {
    let vm: VirtualMachine
    let onSave: (VMConfiguration) -> Void

    @State private var config: VMConfiguration
    @Environment(\.dismiss) private var dismiss

    init(vm: VirtualMachine, onSave: @escaping (VMConfiguration) -> Void) {
        self.vm = vm
        self.onSave = onSave
        self._config = State(initialValue: vm.configuration ?? VMConfiguration(name: vm.name, os: vm.os))
    }

    var body: some View {
        Form {
            Section("基本信息") {
                TextField("名称", text: $config.name)
                TextField("操作系统", text: $config.os)
            }

            Section("硬件配置") {
                HStack {
                    Text("内存")
                    Spacer()
                    TextField("MB", value: $config.memorySizeMB, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                    Text("MB")
                        .foregroundStyle(.secondary)
                }
                Stepper("CPU 核心: \(config.cpuCount)", value: $config.cpuCount, in: 1...8)
            }

            Section("磁盘") {
                if let disk = config.diskImagePath {
                    LabeledContent("路径") {
                        Text(disk)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if let size = diskFileSize {
                        LabeledContent("占用") {
                            Text(size)
                        }
                    }
                } else {
                    Text("无磁盘 (使用 initrd)")
                        .foregroundStyle(.secondary)
                }
            }

            Section("内核") {
                if let kernel = config.kernelPath {
                    LabeledContent("内核路径") {
                        Text(kernel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else {
                    Text("无内核")
                        .foregroundStyle(.secondary)
                }
                if let initrd = config.initrdPath {
                    LabeledContent("Initrd 路径") {
                        Text(initrd)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } else {
                    Text("无 Initrd")
                        .foregroundStyle(.secondary)
                }
            }

            Section("启动参数") {
                TextField("命令行参数", text: $config.cmdline, axis: .vertical)
                    .font(.caption.monospaced())
            }

            Section("网络") {
                Toggle("SSH 端口转发", isOn: $config.enableSSHPortForwarding)
                if config.enableSSHPortForwarding {
                    HStack {
                        Text("主机端口")
                        Spacer()
                        TextField("端口", value: $config.hostSSHPort, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }
                }
            }

            Section("显示") {
                Picker("显示模式", selection: $config.displayMode) {
                    Text("串口").tag(VMDisplayMode.serial)
                    Text("VNC").tag(VMDisplayMode.vnc(port: 5900))
                }
                if case .vnc(let port) = config.displayMode {
                    HStack {
                        Text("VNC 端口")
                        Spacer()
                        TextField("端口", value: Binding(
                            get: {
                                if case .vnc(let p) = config.displayMode { return p }
                                return 5900
                            },
                            set: { config.displayMode = .vnc(port: $0) }
                        ), format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }
                }
            }
        }
        .navigationTitle(vm.name)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    onSave(config)
                    dismiss()
                }
            }
        }
    }

    private var diskFileSize: String? {
        guard let path = config.diskImagePath,
              FileManager.default.fileExists(atPath: path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? UInt64 else {
            return nil
        }
        if size >= 1_073_741_824 {
            return String(format: "%.1f GB", Double(size) / 1_073_741_824)
        }
        return "\(size / 1_048_576) MB"
    }
}
