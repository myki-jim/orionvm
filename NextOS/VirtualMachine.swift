import Foundation

struct VirtualMachine: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var os: String
    var state: VMState
    var configuration: VMConfiguration?
}

enum VMState: String, CaseIterable, Codable {
    case stopped
    case running
    case paused

    var displayName: String {
        switch self {
        case .stopped: return "Stopped"
        case .running: return "Running"
        case .paused: return "Paused"
        }
    }
}
