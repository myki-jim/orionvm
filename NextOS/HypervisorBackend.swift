import Foundation

protocol HypervisorBackend: AnyObject {
    var isRunning: Bool { get }
    var configuration: VMConfiguration { get }

    func start() async throws
    func stop() async throws
    func pause() async throws
    func resume() async throws
}
