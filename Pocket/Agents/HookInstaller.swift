import Foundation

enum HookStatus: Equatable { case agentMissing, notInstalled, installed, unsupported, error(String) }

/// Adds and removes Pocket's hook in each agent's own settings. STUB: replaced by the agents worker.
struct HookInstaller {
    /// Tests pass a temporary folder here.
    var home = FileManager.default.homeDirectoryForCurrentUser

    func status(of kind: AgentKind) -> HookStatus { .notInstalled }
    func install(_ kind: AgentKind) throws {}
    func remove(_ kind: AgentKind) throws {}
}
