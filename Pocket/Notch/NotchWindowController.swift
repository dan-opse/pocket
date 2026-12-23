import AppKit

/// Owns the notch window: puts it on the right screen and connects it to the pointer and the services.
final class NotchWindowController {
    let services: Services
    private let runner: ServiceRunner
    private let pointer = PointerTracker()
    private var model: NotchModel?
    private var window: NotchWindow?
    private var tasks: [Task<Void, Never>] = []
    private var screenObserver: (any NSObjectProtocol)?
    private var pointerWasNear = false

    /// How far the pointer may stray from the open notch before it closes.
    /// About one row, so dismissing the last agent does not close it under your pointer.
    private static let hoverMargin: CGFloat = 28

    init(services: Services) {
        self.services = services
        runner = ServiceRunner(services: services)
    }

    func start() {
        guard window == nil else { return }
        runner.start()
        watchScreens()
        placeWindow()
    }

    func stop() {
        runner.stop()
        pointer.stop()
        tasks.forEach { $0.cancel() }
        tasks = []
        screenObserver.map(NotificationCenter.default.removeObserver)
        screenObserver = nil
        window?.close()
        window = nil
        model = nil
    }

    // MARK: Window

    /// Plugging in or removing a display can move or remove the notch.
    private func watchScreens() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeWindow() }
        }
    }

    /// With no screen at all (lid closed) this does nothing; the next screen change calls it again.
    private func placeWindow() {
        guard let geometry = NotchGeometry.current(preferring: services.settings.screen?.id) else { return }
        if let model {
            model.geometry = geometry
        } else {
            makeWindow(geometry: geometry)
        }
        window?.setFrame(geometry.windowFrame, display: true)
        updatePointer()
    }

    private func makeWindow(geometry: NotchGeometry) {
        let model = NotchModel(services: services, geometry: geometry)
        self.model = model
        window = NotchWindow(content: NotchRootView(model: model))
        window?.onKeyboardChange = { [weak model] in model?.keyboardChanged(isHere: $0) }
        pointer.start { [weak self] in self?.updatePointer() }
        tasks = [Task { await watchLayout(of: model) }, Task { await watchAlerts(for: model) }, Task { await watchChosenScreen() },
                 Task { await watchKeepAlertsOpen(for: model) }]
    }

    // MARK: Reacting to changes

    /// The notch can grow or shrink under a pointer that is standing still.
    private func watchLayout(of model: NotchModel) async {
        for await (_, showsAgents, _) in Observations({
            (model.layout, model.isOpen && model.tab == .agents, model.tabs.isEmpty)
        }) {
            if Task.isCancelled { return }
            if !model.isOpen { window?.giveBackKeyboard() }
            model.services.agents.isShown = showsAgents
            updatePointer()
        }
    }

    private func watchChosenScreen() async {
        let settings = services.settings
        for await _ in Observations({ settings.screen }) {
            if Task.isCancelled { return }
            placeWindow()
        }
    }

    private func watchKeepAlertsOpen(for model: NotchModel) async {
        let settings = services.settings
        for await _ in Observations({ settings.keepAlertsOpen }) {
            if Task.isCancelled { return }
            model.keepAlertsOpenChanged()
        }
    }

    private func watchAlerts(for model: NotchModel) async {
        for await sessions in Observations({ model.sessions }) {
            if Task.isCancelled { return }
            model.checkForAlerts(in: sessions)
        }
    }

    private func updatePointer() {
        guard let model, let window else { return }
        // With nothing to show, the pill would only cover the menu bar and take its clicks.
        guard !model.tabs.isEmpty else {
            if model.isOpen { model.close() }
            pointerWasNear = false
            pointer.hide()
            return window.orderOut(nil)
        }
        if !window.isVisible { window.orderFrontRegardless() }
        let point = NSEvent.mouseLocation
        let drawn = model.geometry.frame(for: model.layout)
        var shape = drawn
        // At the very top of the screen the pointer sits exactly on the frame's edge, which counts as outside.
        // Less than a point, as another display may start right above.
        shape.size.height += 0.5

        let hoverArea = model.isOpen ? shape.insetBy(dx: -Self.hoverMargin, dy: -Self.hoverMargin) : shape
        // A little wider than the notch, so a pointer arriving right on its edge is not missed.
        let isNear = shape.insetBy(dx: -Self.hoverMargin, dy: -Self.hoverMargin).contains(point)
        // Only the drawn shape, so that clicks beside it still reach the app underneath.
        pointer.watch(drawn, below: window)
        // Mouse moves are only followed around the notch, so Pocket sleeps while you work elsewhere.
        pointer.follow(isNear || pointerWasNear)

        // A held button means a drag, such as the progress bar. Wait for it to end.
        guard NSEvent.pressedMouseButtons == 0 else { return }
        pointerWasNear = isNear
        pointer.follow(isNear)

        model.pointerChanged(isInside: hoverArea.contains(point))
        // The window is bigger than the notch. This is what lets clicks beside it reach the app below.
        window.ignoresMouseEvents = !shape.contains(point)
    }
}
