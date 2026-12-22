import Foundation

/// Watches every agent on this Mac. STUB: replaced by the agents worker.
@Observable
final class AgentMonitor {
    /// Most urgent first.
    private(set) var sessions: [AgentSession]

    init(sessions: [AgentSession] = []) { self.sessions = sessions }

    func start() {}
    func stop() {}
    /// Hides a finished or waiting session until it changes again.
    func dismiss(_ session: AgentSession) {}
}
