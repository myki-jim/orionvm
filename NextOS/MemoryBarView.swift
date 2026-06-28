import SwiftUI
import Combine
#if os(iOS)
import Darwin
#endif

// MARK: - Memory Query

struct MemorySnapshot {
    var totalMB: Double = 0
    var availMB: Double = 0
    var appMB: Double = 0
    var vmConfiguredMB: Double = 0

    var otherMB: Double { max(0, totalMB - availMB - appMB) }
}

#if os(iOS)
func fetchMemorySnapshot(vmMemoryMB: Double) -> MemorySnapshot {
    var snap = MemorySnapshot()
    let total = ProcessInfo.processInfo.physicalMemory
    snap.totalMB = Double(total) / (1024 * 1024)

    // free pages via host_statistics64
    var pageSize: vm_size_t = 0
    host_page_size(mach_host_self(), &pageSize)
    let pageSize64 = UInt64(pageSize)

    var hostInfo = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
    let hostPort = mach_host_self()
    let hostResult = withUnsafeMutablePointer(to: &hostInfo) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
        }
    }
    if hostResult == KERN_SUCCESS {
        let availPages = hostInfo.free_count + hostInfo.inactive_count + hostInfo.speculative_count
        snap.availMB = Double(availPages) * Double(pageSize64) / (1024 * 1024)
    }

    // phys_footprint of this process (includes QEMU guest RAM on iOS)
    var taskInfo = task_vm_info_data_t()
    var taskCount = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let taskResult = withUnsafeMutablePointer(to: &taskInfo) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(taskCount)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &taskCount)
        }
    }
    if taskResult == KERN_SUCCESS {
        snap.appMB = Double(taskInfo.phys_footprint) / (1024 * 1024)
    }

    snap.vmConfiguredMB = vmMemoryMB
    return snap
}
#endif

// MARK: - Memory Bar View

struct MemoryBarView: View {
    let vmMemoryMB: Double

    @State private var snapshot = MemorySnapshot()

    var body: some View {
        HStack(spacing: 8) {
            // Bar segments
            GeometryReader { geo in
                let total = max(snapshot.totalMB, 1)
                let freeW = geo.size.width * CGFloat(snapshot.availMB / total)
                let otherW = geo.size.width * CGFloat(snapshot.otherMB / total)
                let appW = geo.size.width * CGFloat(snapshot.appMB / total)

                HStack(spacing: 0) {
                    Rectangle()
                        .fill(.green.opacity(0.7))
                        .frame(width: max(0, freeW))
                    Rectangle()
                        .fill(.blue.opacity(0.5))
                        .frame(width: max(0, otherW))
                    Rectangle()
                        .fill(appColor)
                        .frame(width: max(0, appW))
                }
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .frame(height: 10)

            // Free memory label
            Text("Avail \(snapshot.availMB, specifier: "%.0f")M")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .onAppear {
            #if os(iOS)
            snapshot = fetchMemorySnapshot(vmMemoryMB: Double(vmMemoryMB))
            #endif
        }
        .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
            #if os(iOS)
            snapshot = fetchMemorySnapshot(vmMemoryMB: Double(vmMemoryMB))
            #endif
        }
    }

    private var appColor: Color {
        if snapshot.vmConfiguredMB > 0 && snapshot.appMB > snapshot.vmConfiguredMB * 1.5 {
            return .orange.opacity(0.8)
        }
        return .orange.opacity(0.6)
    }
}
