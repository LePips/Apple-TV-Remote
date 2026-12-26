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
    private var trackingPad = false
    private var scrolling = false
    private var endScroll: Task<Void, Never>?
    var model = RemoteModel.clickpad {
        didSet {
            needsDisplay = true
            updateAccessibility()
        }
    }

    init(remote: Remote, controls: RemoteMenu, settings: Preferences) {
        self.remote = remote
        self.controls = controls
        self.settings = settings
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        observeInput()
    }

    required init?(coder: NSCoder) { fatalError("Use init(remote:controls:)") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var canUseTrackpad: Bool {
        settings.directTrackpad && remote.ready && remote.trackpad && trackingMenus == 0 &&
            window?.isKeyWindow == true && NSApp.isActive && NSApp.modalWindow == nil
    }

    func updateTrackpad() {
        guard canUseTrackpad else { stopTrackpad(); return }
        guard !sensorActive, !settings.trackpadUnavailable else { return }
        sensorActive = sensor.start { [weak self] frame in
            guard let self, self.canUseTrackpad else { return }
            if frame.count > 0 { self.lastContact = ProcessInfo.processInfo.systemUptime }
            let blocked = self.trackingPad || self.scrolling || self.mouseKey != nil ||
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
        toolTip = remote.ready ? nil : remote.status
        updateTrackpad()
        for case let control as AccessibleKey in accessibilityChildren() ?? [] {
            control.setAccessibilityEnabled(remote.ready)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        context.scaleBy(x: bounds.width / model.size.width, y: bounds.height / model.size.height)
        RemoteFace(model: model, pressed: remote.pressed, contact: remote.finger).draw()
    }

    private func designPoint(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: point.x * model.size.width / bounds.width,
                       y: point.y * model.size.height / bounds.height)
    }

    func cancel() {
        _ = direct.interrupt()
        mouseKey = nil
        trackingPad = false
        finishScroll()
        remote.releaseAll()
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
        let key = model.key(at: point)
        if key == nil && !model.isPad(point) {
            window?.performDrag(with: event)
            return
        }
        guard remote.ready else { rightMouseDown(with: event); return }
        if let key {
            mouseKey = key
            remote.down(key)
        } else {
            trackingPad = true
            remote.padDown(model.padPoint(point), touchOnly: event.modifierFlags.contains(.option), on: model)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if trackingPad { remote.padDrag(model.padPoint(designPoint(event))) }
    }

    override func mouseUp(with event: NSEvent) {
        if let mouseKey { remote.up(mouseKey) }
        if trackingPad {
            // The mouse-up can carry the final position of a coalesced drag.
            remote.padDrag(model.padPoint(designPoint(event)))
            remote.padUp()
        }
        mouseKey = nil
        trackingPad = false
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
        guard remote.trackpad, !trackingPad, event.momentumPhase.isEmpty else { return }
        // A two-finger swipe can arrive both as contacts and a scroll event.
        if sensorActive && !scrolling && event.hasPreciseScrollingDeltas &&
            ProcessInfo.processInfo.systemUptime - lastContact < 0.10 { return }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            finishScroll()
            return
        }
        guard scrolling || model.isPad(designPoint(event)) else { return }
        // Trackpad swipes follow the fingers even with natural scrolling off.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? sign * 0.65 : 14
        let dx = event.scrollingDeltaX * scale
        let dy = event.scrollingDeltaY * scale
        guard dx != 0 || dy != 0 else { return }
        if !scrolling {
            if direct.interrupt() != nil { remote.lift() }
            scrolling = true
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
        guard scrolling else { return }
        scrolling = false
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
            let sx = bounds.width / model.size.width, sy = bounds.height / model.size.height
            child.setAccessibilityFrameInParentSpace(CGRect(x: frame.minX * sx, y: (model.size.height - frame.maxY) * sy,
                                                          width: frame.width * sx, height: frame.height * sy))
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
