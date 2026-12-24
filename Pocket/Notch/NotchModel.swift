import AppKit

/// Decides whether the notch is open, which tab it shows and how big it is. The views only draw this.
@Observable
final class NotchModel {
    let services: Services
    var geometry: NotchGeometry
    private(set) var isOpen = false
    /// The tab last picked. Read `tab` instead: this one may have been switched off since.
    private var pickedTab = NotchTab.music

    /// The agent being looked at up close. Nil shows the list.
    var openedSessionID: AgentSession.ID?

    /// True while you are typing in the notch, which keeps it open wherever the pointer goes.
    private(set) var hasKeyboard = false
    private var pointerIsInside = false
    /// True while the notch is open because an agent asked, not because of the pointer.
    private var openedByAlert = false
    /// True when an agent asked while you were typing. It is shown once you are done.
    private var missedAlert = false
    private var waitingIDs: Set<AgentSession.ID> = []
    /// True while an alert must stay on screen until it is dealt with, whatever the pointer does.
    private var isPinned: Bool { openedByAlert && services.settings.keepAlertsOpen && !waitingIDs.isEmpty }
    private var pendingHover: Task<Void, Never>?
    private var alertTimeout: Task<Void, Never>?
    @ObservationIgnored private let ping = NSSound(named: "AgentPing")

    init(services: Services, geometry: NotchGeometry) {
        self.services = services
        self.geometry = geometry
    }

    // MARK: What to show

    var tabs: [NotchTab] { NotchTab.allCases.filter { $0.isEnabled(in: services.settings) } }
    var tab: NotchTab? { tabs.contains(pickedTab) ? pickedTab : tabs.first }
    var track: Track? { services.settings.showMusic ? services.nowPlaying.track : nil }
    var sessions: [AgentSession] { services.settings.showAgents ? services.agents.sessions : [] }

    var openedSession: AgentSession? { sessions.first { $0.id == openedSessionID } }
    /// The most urgent agent that is stuck without you. While you look at one agent, only that one counts,
    /// so that a button for another doesn't sit above it.
    var sessionToAttend: AgentSession? {
        (openedSession.map { [$0] } ?? sessions).first { [.needsApproval, .failed].contains($0.state) }
    }

    var collapsed: CollapsedContent {
        CollapsedContent(hasMusic: track != nil, session: sessions.first { $0.state.showsWhenCollapsed })
    }

    // MARK: Size

    var layout: NotchLayout {
        isOpen ? openLayout : collapsed.layout(around: geometry.notchSize)
    }

    private var openLayout: NotchLayout {
        let content = switch tab {
        case .agents: openedSession == nil ? AgentsView.height(for: sessions.count) : AgentDetailView.height
        default: MusicView.height
        }
        return NotchLayout(size: CGSize(width: NotchGeometry.openWidth, height: geometry.notchSize.height + content))
    }

    // MARK: Opening and closing

    func pick(_ tab: NotchTab) {
        pickedTab = tab
        backToList()
    }

    /// Choosing to leave the question counts as dealing with it, so the pointer closes the notch again.
    func backToList() {
        openedSessionID = nil
        openedByAlert = false
    }

    func open() {
        guard !isOpen, !tabs.isEmpty else { return }
        isOpen = true
    }

    func close() {
        isOpen = false
        openedByAlert = false
        openedSessionID = nil
        alertTimeout?.cancel()
    }

    /// Clicking a text box in the notch takes the keyboard, and clicking anywhere else gives it back.
    func keyboardChanged(isHere: Bool) {
        // Sending an answer gives the keyboard back before the new list of sessions gets here. Look now,
        // or the notch could close with another question still waiting.
        if !isHere, hasKeyboard, services.settings.openForAlerts { checkForAlerts(in: sessions) }
        hasKeyboard = isHere
        if !isHere, missedAlert {
            missedAlert = false
            if services.settings.openForAlerts, !waitingIDs.isEmpty {
                // From here on it counts as opened by the alert, so it moves on to the question and closes by itself.
                openedByAlert = true
                showAlert()
                return checkForAlerts(in: sessions)
            }
        }
        if isHere {
            if !isPinned { openedByAlert = false }
        } else if !pointerIsInside, !isPinned {
            close()
        }
    }

    /// The short waits stop the notch flashing open when the pointer only passes by.
    func pointerChanged(isInside: Bool) {
        guard isInside != pointerIsInside else { return }
        pointerIsInside = isInside
        pendingHover?.cancel()
        pendingHover = Task {
            try? await Task.sleep(for: .milliseconds(isInside ? 120 : 250))
            guard !Task.isCancelled else { return }
            if isInside { openFromHover() } else if !hasKeyboard, !isPinned { close() }
        }
    }

    private func openFromHover() {
        // From here on, moving the pointer away is what closes it. Not for an alert that has to stay.
        if !isPinned { openedByAlert = false }
        guard !isOpen else { return }
        open()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Opens when a session starts waiting for the user, and closes again once none are.
    func checkForAlerts(in sessions: [AgentSession]) {
        let nowWaiting = Set(sessions.filter { $0.state == .needsApproval }.map(\.id))
        let hasNewAlert = !nowWaiting.subtracting(waitingIDs).isEmpty
        // The question on screen was just answered, so another one that waits can be next.
        let wasAnswered = openedSessionID.map { waitingIDs.contains($0) && !nowWaiting.contains($0) } ?? false
        waitingIDs = nowWaiting
        if hasNewAlert, services.settings.soundForAlerts { playPing() }

        // Don't pull the page away while you are typing on it.
        if hasNewAlert, services.settings.openForAlerts {
            if hasKeyboard { missedAlert = true } else { showAlert() }
        }
        // A new question also takes over from another agent's page, where nothing would show it.
        let takesOver = hasNewAlert && isOpen && services.settings.openForAlerts && openedSessionID != nil
        if openedByAlert || takesOver || wasAnswered, !nowWaiting.isEmpty {
            // Don't pull the page away while you are typing on it.
            guard !hasKeyboard else {
                if wasAnswered { missedAlert = true }
                return
            }
            // Go straight to the question, then on to the next once that is answered.
            if openedSessionID.map(nowWaiting.contains) != true {
                openedSessionID = sessions.first { nowWaiting.contains($0.id) }?.id
                // Each question gets the full time, not what the last one left over.
                if openedByAlert { closeIfIgnored() }
            }
        } else if nowWaiting.isEmpty, openedByAlert {
            // While you are still using the notch, moving away closes it instead.
            if pointerIsInside || hasKeyboard { openedByAlert = false } else { close() }
        }
    }

    private func showAlert() {
        pickedTab = .agents
        if !isOpen || !pointerIsInside || services.settings.keepAlertsOpen { openedByAlert = true }
        // The pointer may have just left, which would close the notch before the question is seen.
        if !pointerIsInside { pendingHover?.cancel() }
        open()
        if openedByAlert { closeIfIgnored() }
    }

    /// Also applies the choice to an alert that is already open.
    func keepAlertsOpenChanged() {
        if openedByAlert { closeIfIgnored() }
    }

    /// Starts over if the last ping is still playing, since a sound can't overlap itself.
    private func playPing() {
        ping?.stop()
        ping?.play()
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
