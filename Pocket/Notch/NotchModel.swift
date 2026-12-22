import AppKit

/// Decides whether the notch is open, which tab it shows and how big it is. The views only draw this.
@Observable
final class NotchModel {
    let services: Services
    var geometry: NotchGeometry
    private(set) var isOpen = false
    /// The tab last picked. Read `tab` instead: this one may have been switched off since.
    private var pickedTab = NotchTab.music

    private var pointerIsInside = false
    /// True while the notch is open because an agent asked, not because of the pointer.
    private var openedByAlert = false
    private var waitingIDs: Set<AgentSession.ID> = []
    private var pendingHover: Task<Void, Never>?
    private var alertTimeout: Task<Void, Never>?

    init(services: Services, geometry: NotchGeometry) {
        self.services = services
        self.geometry = geometry
    }

    // MARK: What to show

    var tabs: [NotchTab] { NotchTab.allCases.filter { $0.isEnabled(in: services.settings) } }
    var tab: NotchTab? { tabs.contains(pickedTab) ? pickedTab : tabs.first }
    var track: Track? { services.settings.showMusic ? services.nowPlaying.track : nil }
    var sessions: [AgentSession] { services.settings.showAgents ? services.agents.sessions : [] }

    var collapsed: CollapsedContent {
        CollapsedContent(hasMusic: track != nil, session: sessions.first { $0.state.showsWhenCollapsed })
    }

    // MARK: Size

    var layout: NotchLayout {
        isOpen ? openLayout : collapsed.layout(around: geometry.notchSize)
    }

    private var openLayout: NotchLayout {
        let content = tab == .agents ? AgentsView.height(for: sessions.count) : MusicView.height
        return NotchLayout(size: CGSize(width: NotchGeometry.openWidth, height: geometry.notchSize.height + content))
    }

    // MARK: Opening and closing

    func pick(_ tab: NotchTab) { pickedTab = tab }

    func open() {
        guard !isOpen, !tabs.isEmpty else { return }
        isOpen = true
    }

    func close() {
        isOpen = false
        openedByAlert = false
        alertTimeout?.cancel()
    }

    /// The short waits stop the notch flashing open when the pointer only passes by.
    func pointerChanged(isInside: Bool) {
        guard isInside != pointerIsInside else { return }
        pointerIsInside = isInside
        pendingHover?.cancel()
        pendingHover = Task {
            try? await Task.sleep(for: .milliseconds(isInside ? 120 : 250))
            guard !Task.isCancelled else { return }
            if isInside { openFromHover() } else { close() }
        }
    }

    private func openFromHover() {
        // From here on, moving the pointer away is what closes it.
        openedByAlert = false
        guard !isOpen else { return }
        open()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Opens when a session starts waiting for the user, and closes again once none are.
    func checkForAlerts(in sessions: [AgentSession]) {
        let nowWaiting = Set(sessions.filter { $0.state == .needsApproval }.map(\.id))
        let hasNewAlert = !nowWaiting.subtracting(waitingIDs).isEmpty
        waitingIDs = nowWaiting

        if hasNewAlert, services.settings.openForAlerts {
            pickedTab = .agents
            if !isOpen {
                openedByAlert = true
                open()
            }
            if openedByAlert { closeIfIgnored() }
        } else if nowWaiting.isEmpty, openedByAlert {
            close()
        }
    }

    /// Closes an alert nobody looked at, unless the user wants alerts to stay.
    /// The closed notch still shows that an agent is waiting.
    private func closeIfIgnored() {
        alertTimeout?.cancel()
        guard !services.settings.keepAlertsOpen else { return }
        alertTimeout = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, openedByAlert, !pointerIsInside else { return }
            close()
        }
    }
}
