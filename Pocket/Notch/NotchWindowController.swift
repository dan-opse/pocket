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
        guard let geometry = NotchGeometry.current() else { return }
        if let model {
            model.geometry = geometry
        } else {
            makeWindow(geometry: geometry)
        }
        window?.setFrame(geometry.windowFrame, display: true)
        window?.orderFrontRegardless()
    }

    private func makeWindow(geometry: NotchGeometry) {
        let model = NotchModel(services: services, geometry: geometry)
        self.model = model
        window = NotchWindow(content: NotchRootView(model: model))
        window?.onKeyboardChange = { [weak model] in model?.keyboardChanged(isHere: $0) }
        pointer.start { [weak self] in self?.updatePointer() }
        tasks = [Task { await watchLayout(of: model) }, Task { await watchAlerts(for: model) }]
    }

    // MARK: Reacting to changes

    /// The notch can grow or shrink under a pointer that is standing still.
    private func watchLayout(of model: NotchModel) async {
        for await _ in Observations({ model.layout }) {
            if Task.isCancelled { return }
            if !model.isOpen { window?.giveBackKeyboard() }
            updatePointer()
        }
    }

    private func watchAlerts(for model: NotchModel) async {
        for await sessions in Observations({ model.sessions }) {
            if Task.isCancelled { return }
            model.checkForAlerts(in: sessions)
        }
    }

    private func updatePointer() {
        // A held button means a drag, such as the progress bar. Wait for it to end.
        guard let model, let window, NSEvent.pressedMouseButtons == 0 else { return }
        let point = NSEvent.mouseLocation
        // This runs on every mouse move, so do nothing more while the pointer stays far from the notch.
        let isNear = window.frame.insetBy(dx: -Self.hoverMargin, dy: -Self.hoverMargin).contains(point)
        guard isNear || pointerWasNear else { return }
        pointerWasNear = isNear

        var shape = model.geometry.frame(for: model.layout)
        // At the very top of the screen the pointer sits just above the frame.
        shape.size.height += 2

        let hoverArea = model.isOpen ? shape.insetBy(dx: -Self.hoverMargin, dy: -Self.hoverMargin) : shape
        model.pointerChanged(isInside: hoverArea.contains(point))
        // The window is bigger than the notch. This is what lets clicks beside it reach the app below.
        window.ignoresMouseEvents = !shape.contains(point)
    }
}
