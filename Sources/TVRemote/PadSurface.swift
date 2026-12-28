import AppKit
import Observation
import SimulatorInput

@MainActor
final class HardwareView: NSView {
    private let remote: Remote
    private let controls: RemoteMenu
    private let settings: Preferences
    private let sensor = TVMacTrackpad()
    private var direct = TrackpadGesture()
    private var sensorActive = false
    private var lastContact = -Double.infinity
    private var trackingMenus = 0
    private var mouseKey: RemoteButton?
    private var padInput = PadInput.idle
    private var endScroll: Task<Void, Never>?
    private var pointer: CGPoint?
    private var sideButtons: [SideButtonView] = []
    var model = RemoteModel.clickpad {
        didSet {
            sideButtons.forEach { $0.removeFromSuperview() }
            sideButtons = model.sideButtons.map { button in
                let view = SideButtonView(button, frame: button.target.applying(scale))
                addSubview(view)
                return view
            }
            updateHover()
            needsDisplay = true
            updateAccessibility()
        }
    }

    init(remote: Remote, controls: RemoteMenu, settings: Preferences) {
        self.remote = remote
        self.controls = controls
        self.settings = settings
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways,
            .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        observeInput()
    }

    required init?(coder: NSCoder) { fatalError("Use init(remote:controls:)") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var canSwipe: Bool {
        remote.ready && remote.trackpad && trackingMenus == 0 &&
            window?.isKeyWindow == true && NSApp.isActive && NSApp.modalWindow == nil
    }

    private var canUseTrackpad: Bool { settings.directTrackpad && canSwipe }

    func updateTrackpad() {
        guard canUseTrackpad else { stopTrackpad(); return }
        guard !sensorActive, !settings.trackpadUnavailable else { return }
        sensorActive = sensor.start { [weak self] frame in
            guard let self, self.canUseTrackpad else { return }
            if frame.count > 0 { self.lastContact = ProcessInfo.processInfo.systemUptime }
            // While Option is held, approaching the on-screen pad must not
            // also swipe the simulator through the Mac's contact stream.
            let blocked = self.padInput != .idle || self.mouseKey != nil || NSEvent.modifierFlags.contains(.option) ||
                NSEvent.pressedMouseButtons != 0
            self.direct.consume(frame, blocked: blocked)?.send(to: self.remote)
        }
        settings.trackpadUnavailable = !sensorActive
    }

    private func stopTrackpad() {
        if !settings.directTrackpad { settings.trackpadUnavailable = false }
        guard sensorActive else { return }
        sensor.stop()
        sensorActive = false
        lastContact = -.infinity
        if direct.interrupt() != nil { remote.lift() }
        direct = TrackpadGesture()
    }

    func menuTracking(_ tracking: Bool) {
        if tracking && trackingMenus == 0 { cancel() }
        trackingMenus = max(0, trackingMenus + (tracking ? 1 : -1))
        updateTrackpad()
    }

    func deactivate() {
        stopTrackpad()
        // Retry a temporarily unavailable device the next time we gain focus.
        settings.trackpadUnavailable = false
        cancel()
    }

    private func observeInput() {
        withObservationTracking {
            _ = remote.pressed
            _ = remote.finger
            _ = remote.status
            _ = remote.target
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.needsDisplay = true
                self.observeInput()
            }
        }
        if !remote.ready { padInput = .idle }
        updateHover()
        updateTrackpad()
        for case let control as AccessibleKey in accessibilityChildren() ?? [] {
            control.setAccessibilityEnabled(remote.ready)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        context.concatenate(scale)
        RemoteFace(model: model, pressed: remote.pressed, contact: remote.finger).draw()
    }

    private var scale: CGAffineTransform {
        CGAffineTransform(scaleX: bounds.width / model.canvasWidth, y: bounds.height / model.size.height)
    }

    private func designPoint(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil).applying(scale.inverted())
    }

    private func updateHover() {
        var hint = remote.ready ? nil : remote.status
        if let pointer, canSwipe, model.isPad(pointer), padInput == .idle {
            hint = "Hold Option and move the pointer to swipe"
        }
        for view in sideButtons {
            let button = view.button
            let highlighted = pointer.map(button.contains) ?? false
            let visible = pointer.map { $0.x < model.size.width || button.frame.union(button.target).contains($0) } ?? false
            view.update(visible: visible, highlighted: highlighted, pressed: remote.pressed.contains(button.key))
            if highlighted && remote.ready { hint = button.key.rawValue }
        }
        if toolTip != hint { toolTip = hint }
    }

    private func hover(at point: CGPoint?, modifiers: NSEvent.ModifierFlags) {
        pointer = point
        let option = modifiers.intersection([.option, .control, .command]) == .option &&
            canSwipe && mouseKey == nil && NSEvent.pressedMouseButtons == 0
        if let action = padInput.hover(at: point, optionHeld: option, on: model) {
            if case .begin = action { direct.interrupt()?.send(to: remote) }
            action.send(to: remote)
        }
        updateHover()
    }

    override func mouseEntered(with event: NSEvent) {
        hover(at: designPoint(event), modifiers: event.modifierFlags)
    }

    override func mouseMoved(with event: NSEvent) {
        hover(at: designPoint(event), modifiers: event.modifierFlags)
    }

    override func mouseExited(with event: NSEvent) {
        hover(at: nil, modifiers: [])
    }

    override func flagsChanged(with event: NSEvent) {
        guard let window else { return }
        let location = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        hover(at: bounds.contains(location) ? location.applying(scale.inverted()) : nil,
              modifiers: event.modifierFlags)
    }

    func cancel() {
        _ = direct.interrupt()
        mouseKey = nil
        finishScroll()
        padInput = .idle
        remote.releaseAll()
        pointer = nil
        updateHover()
    }

    override func rightMouseDown(with event: NSEvent) {
        cancel()
        NSMenu.popUpContextMenu(controls.controlsMenu(), with: event, for: self)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        if direct.interrupt() != nil { remote.lift() }
        finishScroll()
        let point = designPoint(event)
        pointer = point
        let key = model.key(at: point)
        let option = event.modifierFlags.contains(.option)
        if padInput == .option && option && model.isPad(point) {
            // An Option-drag can continue the existing contact without a second touchdown.
            padInput = .drag
            remote.padDrag(model.padPoint(point))
            return
        }
        padInput.hover(at: nil, optionHeld: false, on: model)?.send(to: remote)
        if key == nil && !model.isPad(point) {
            guard point.x < model.size.width else { return }
            window?.performDrag(with: event)
            return
        }
        guard remote.ready else { rightMouseDown(with: event); return }
        if let key {
            mouseKey = key
            remote.down(key)
        } else {
            padInput = .drag
            remote.padDown(model.padPoint(point), touchOnly: option, on: model)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if padInput == .drag { remote.padDrag(model.padPoint(designPoint(event))) }
    }

    override func mouseUp(with event: NSEvent) {
        let point = designPoint(event)
        pointer = bounds.contains(convert(event.locationInWindow, from: nil)) ? point : nil
        if let mouseKey { remote.up(mouseKey) }
        if padInput == .drag {
            // The mouse-up can carry the final position of a coalesced drag.
            remote.padDrag(model.padPoint(point))
            remote.padUp()
            padInput = .idle
        }
        mouseKey = nil
        updateHover()
    }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
              let key = RemoteButton.key(event.keyCode) else { super.keyDown(with: event); return }
        if event.modifierFlags.contains(.shift), let direction = SwipeDirection(arrow: key) {
            if !event.isARepeat { remote.swipe(direction) }
        } else if !event.isARepeat {
            remote.down(key)
        }
    }

    override func keyUp(with event: NSEvent) {
        if let key = RemoteButton.key(event.keyCode) { remote.up(key) }
        else { super.keyUp(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        guard remote.trackpad, padInput == .idle || padInput == .scroll, event.momentumPhase.isEmpty else { return }
        // A two-finger swipe can arrive both as contacts and a scroll event.
        if sensorActive && padInput != .scroll && event.hasPreciseScrollingDeltas &&
            ProcessInfo.processInfo.systemUptime - lastContact < 0.10 { return }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            finishScroll()
            return
        }
        guard padInput == .scroll || model.isPad(designPoint(event)) else { return }
        // Trackpad swipes follow the fingers even with natural scrolling off.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? sign * 0.65 : 14
        let dx = event.scrollingDeltaX * scale
        let dy = event.scrollingDeltaY * scale
        guard dx != 0 || dy != 0 else { return }
        if padInput != .scroll {
            if direct.interrupt() != nil { remote.lift() }
            padInput = .scroll
            remote.beginTouch(CGPoint(x: Clickpad.size / 2, y: Clickpad.size / 2))
        }
        if let last = remote.scrollPosition {
            remote.moveTouch(CGPoint(x: last.x * Clickpad.size + dx, y: last.y * Clickpad.size - dy))
        }
        endScroll?.cancel()
        endScroll = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
            self?.finishScroll()
        }
    }

    private func finishScroll() {
        endScroll?.cancel()
        guard padInput == .scroll else { return }
        padInput = .idle
        remote.lift()
    }

    private func updateAccessibility() {
        setAccessibilityLabel(model.displayName)
        let p = model.surface
        var items = model.controls
        if model == .clickpad {
            for (key, x, y) in [(RemoteButton.up, 0.5, 0.1), (.down, 0.5, 0.9), (.left, 0.1, 0.5), (.right, 0.9, 0.5)] {
                items.append((key, CGRect(x: p.minX + p.width * x - 24, y: p.minY + p.height * y - 24, width: 48, height: 48)))
            }
        }
        items.append((.select, model == .touch ? p : p.insetBy(dx: 55, dy: 55)))
        let elements = items.map { key, frame in
            let child = AccessibleKey()
            child.setAccessibilityEnabled(remote.ready)
            child.setAccessibilityRole(.button)
            child.setAccessibilityLabel(key.rawValue)
            child.setAccessibilityParent(self)
            let target = model.sideButtons.first { $0.key == key }.map { frame.union($0.target) } ?? frame
            let flipped = CGRect(x: target.minX, y: model.size.height - target.maxY,
                                 width: target.width, height: target.height)
            child.setAccessibilityFrameInParentSpace(flipped.applying(scale))
            child.activate = { [weak remote] in remote?.tap(key) }
            return child
        }
        setAccessibilityChildren(elements)
    }
}

private final class AccessibleKey: NSAccessibilityElement {
    var activate: (() -> Void)?
    override func accessibilityPerformPress() -> Bool {
        activate?()
        return true
    }
}
