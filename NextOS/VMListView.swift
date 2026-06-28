import SwiftUI

// MARK: - Navigation container (adaptive split/stack)

struct VMNavigationContainer: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var viewModel = VMListViewModel()
    @State private var selectedVM: VirtualMachine?
    @State private var selectedBackend: QEMUBackend?
    @State private var showingCreateSheet = false

    var body: some View {
        if sizeClass == .regular {
            vmSplitView
        } else {
            vmStackView
        }
    }

    // MARK: - Compact (portrait): NavigationStack

    private var vmStackView: some View {
        NavigationStack {
            VMListContent(
                viewModel: viewModel,
                selectedBackend: $selectedBackend,
                selectedVM: $selectedVM,
                showingCreateSheet: $showingCreateSheet
            )
            .navigationDestination(item: $selectedBackend) { backend in
                TerminalConsoleView(backend: backend, onStop: {
                    viewModel.stopVM(for: backend)
                    selectedBackend = nil
                })
            }
            .navigationDestination(item: $selectedVM) { vm in
                VMDetailView(vm: vm) { config in
                    viewModel.updateConfiguration(for: vm, config: config)
                }
            }
        }
    }

    // MARK: - Regular (landscape): NavigationSplitView

    private var vmSplitView: some View {
        NavigationSplitView {
            VMListSidebar(
                viewModel: viewModel,
                selectedVM: $selectedVM,
                selectedBackend: $selectedBackend,
                showingCreateSheet: $showingCreateSheet
            )
            .navigationSplitViewColumnWidth(min: 280, ideal: 320)
        } detail: {
            splitDetail
        }
    }

    @ViewBuilder
    private var splitDetail: some View {
        if let vm = selectedVM {
            if vm.state == .running, let backend = viewModel.backend(for: vm) as? QEMUBackend {
                TerminalConsoleView(backend: backend, onStop: {
                    viewModel.stopVM(for: backend)
                    selectedVM = nil
                })
            } else {
                VMDetailView(vm: vm) { config in
                    viewModel.updateConfiguration(for: vm, config: config)
                }
            }
        } else {
            ContentUnavailableView(
                "选择虚拟机",
                systemImage: "rectangle.leftthird.inset.filled",
                description: Text("从左侧列表选择一个虚拟机查看详情或连接控制台")
            )
        }
    }
}

// MARK: - Sidebar (split view mode)

struct VMListSidebar: View {
    let viewModel: VMListViewModel
    @Binding var selectedVM: VirtualMachine?
    @Binding var selectedBackend: QEMUBackend?
    @Binding var showingCreateSheet: Bool

    var body: some View {
        List(selection: $selectedVM) {
            ForEach(viewModel.vms) { vm in
                VMRowView(vm: vm, viewModel: viewModel, onConsole: {
                    selectedBackend = viewModel.backend(for: vm) as? QEMUBackend
                    selectedVM = vm
                }, onEdit: {
                    selectedVM = vm
                })
                .tag(vm)
            }
        }
        .navigationTitle("虚拟机")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showingCreateSheet = true } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            CreateVMSheet { name, os in
                viewModel.addVM(name: name, os: os)
            }
        }
    }
}

// MARK: - Stack content (compact mode)

struct VMListContent: View {
    let viewModel: VMListViewModel
    @Binding var selectedBackend: QEMUBackend?
    @Binding var selectedVM: VirtualMachine?
    @Binding var showingCreateSheet: Bool

    var body: some View {
        VStack(spacing: 0) {
            MemoryBarView(vmMemoryMB: Double(viewModel.totalVMMemoryMB))
            List {
                ForEach(viewModel.vms) { vm in
                    VMRowView(vm: vm, viewModel: viewModel, onConsole: {
                        selectedBackend = viewModel.backend(for: vm) as? QEMUBackend
                    }, onEdit: {
                        selectedVM = vm
                    })
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("OrionVM")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showingCreateSheet = true } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            CreateVMSheet { name, os in
                viewModel.addVM(name: name, os: os)
            }
        }
    }
}

// MARK: - VM Row View

struct VMRowView: View {
    let vm: VirtualMachine
    let viewModel: VMListViewModel
    let onConsole: () -> Void
    var onEdit: (() -> Void)?
    @State private var diskSizeMB: UInt64?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.name)
                        .font(.headline)
                    HStack(spacing: 8) {
                        Text(vm.os)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let disk = diskSizeDisplay {
                            Text(disk)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                        }
                        if let mem = memoryDisplay {
                            Text(mem)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
                Spacer()
                stateBadge

                if onEdit != nil {
                    Button {
                        onEdit?()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 12) {
                Button("Start") {
                    if let backend = viewModel.start(vm) {
                        onConsole()
                        _ = backend
                    }
                }
                .disabled(vm.state == .running || viewModel.runningVMCount > 0)

                if vm.state == .running {
                    Button("Console") {
                        onConsole()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Spacer()

                Button("Delete", role: .destructive) {
                    viewModel.delete(vm)
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
        .onAppear {
            diskSizeMB = viewModel.diskSizeMB(for: vm)
        }
    }

    private var stateBadge: some View {
        Text(vm.state.displayName)
            .font(.caption)
            .fontWeight(.medium)
            .foregroundStyle(vm.state == .running ? .white : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(vm.state == .running ? Color.green : Color.secondary.opacity(0.2), in: Capsule())
    }

    private var diskSizeDisplay: String? {
        guard let mb = diskSizeMB else { return nil }
        if mb >= 1024 {
            return String(format: "%.1f GB", Double(mb) / 1024)
        }
        return "\(mb) MB"
    }

    private var memoryDisplay: String? {
        guard let config = vm.configuration else { return nil }
        let mb = config.memorySizeMB
        if mb >= 1024 {
            return String(format: "%.0f GB", Double(mb) / 1024)
        }
        return "\(mb) MB"
    }
}
