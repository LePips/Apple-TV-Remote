import Observation
import Foundation
import SimulatorInput

@MainActor @Observable
final class Remote {
    private let link = SimulatorLink()
    private var preferred = UserDefaults.standard.string(forKey: "simulator")
    // A saved preference may fall back to the only running TV at launch. Once
    // connected, only an explicit choice can redirect input to a different TV.
    private var sessionID: String?
    private var remainingRetries = 0
    private(set) var devices: [Destination] = []
    private(set) var target: Destination?
    private(set) var ready = false
    private(set) var trackpad = false
    private(set) var problem: String?
    private(set) var searching = true
    private(set) var pressed = Set<RemoteButton>()
    private var stroke: PadStroke?
    private var sampling: Task<Void, Never>?
    var finger: CGPoint? { stroke?.position }
    var scrollPosition: CGPoint? { stroke?.target }
    private var generation = 0
    private var shortcut: Task<Void, Never>?
    private var pendingSelect: Task<Void, Never>?
    private var padOrigin: CGPoint?
    private var padButton: RemoteButton?

    var status: String {
        if let problem { return problem }
        if ready {
            return trackpad ? "Click to select  ·  Hold Option and move to swipe" : "Buttons only. Trackpad unavailable."
        }
        if target != nil { return "Connecting to tvOS…" }
        if searching { return "Looking for tvOS simulators…" }
        return devices.isEmpty ? "Start a tvOS simulator in Device Hub." : "Right-click to choose a simulator."
    }

    func scan() async {
        guard !Task.isCancelled else { return }
        let attempt = generation
        do {
            let list = try await link.discover()
            guard !Task.isCancelled, attempt == generation else { return }
            if devices != list { devices = list }
            searching = false
            let next: Destination?
            if let sessionID {
                next = list.first { $0.id == sessionID }
            } else {
                next = Destination.choose(list, preferred: preferred)
            }
            if let target, target == next {
                // A booted simulator can appear before its input service is ready.
                if problem != nil && remainingRetries > 0 {
                    connect(target, retries: remainingRetries - 1)
                }
            } else if let next {
                connect(next)
            } else if target != nil || problem != nil {
                disconnect()
            }
        } catch {
            guard !Task.isCancelled, attempt == generation else { return }
            searching = false
            devices = []
            disconnect()
            problem = error.localizedDescription
        }
    }

    func choose(_ device: Destination) {
        preferred = device.id
        UserDefaults.standard.set(device.id, forKey: "simulator")
        connect(device)
    }

    func retry() {
        if let target { connect(target) }
        else {
            let attempt = generation
            Task { if attempt == generation { await scan() } }
        }
    }

    private func connect(_ device: Destination, retries: Int = 3) {
        disconnect()
        sessionID = device.id
        remainingRetries = retries
        target = device
        let attempt = generation
        Task {
            guard attempt == generation else { return }
            do {
                let supportsTouch = try await link.connect(id: device.id)
                guard attempt == generation else { return }
                trackpad = supportsTouch
                remainingRetries = 3
                ready = true
            } catch {
                guard attempt == generation else { return }
                problem = error.localizedDescription
            }
        }
    }

    private func stopInput() {
        releaseAll()
        generation += 1
        ready = false
        trackpad = false
        link.disconnect()
    }

    func disconnect() {
        stopInput()
        problem = nil
        target = nil
    }

    func shutdown() {
        disconnect()
        link.finishPendingSends()
    }

    private func send(_ event: SimulatorLink.Event) {
        guard ready else { return }
        let attempt = generation
        link.send(event) { [weak self] reason in
            guard let self, self.generation == attempt else { return }
            self.stopInput()
            self.problem = reason
        }
    }

    func down(_ key: RemoteButton) {
        guard ready, pressed.insert(key).inserted else { return }
        send(.press(key, true))
    }

    func up(_ key: RemoteButton) {
        guard pressed.remove(key) != nil else { return }
        send(.press(key, false))
    }

    func releaseAll() {
        shortcut?.cancel()
        shortcut = nil
        cancelSelect()
        padButton = nil
        padOrigin = nil
        cancelStroke()
        for key in pressed { up(key) }
    }

    // Each shortcut is expressed as real downs and ups, including the pause
    // between the two Home presses. Losing focus cancels the rest of a sequence.
    func tap(_ key: RemoteButton, count: Int = 1, milliseconds: Int = 70) {
        guard ready, shortcut == nil, !pressed.contains(key) else { return }
        down(key)
        shortcut = Task {
            do {
                for index in 0..<count {
                    if index > 0 {
                        try await Task.sleep(for: .milliseconds(80))
                        try Task.checkCancellation()
                        down(key)
                    }
                    try await Task.sleep(for: .milliseconds(milliseconds))
                    try Task.checkCancellation()
                    up(key)
                }
                shortcut = nil
            } catch { /* releaseAll already lifted the button */ }
        }
    }

    private func cancelSelect() {
        pendingSelect?.cancel()
        pendingSelect = nil
    }

    func padDown(_ point: CGPoint, touchOnly: Bool, on model: RemoteModel) {
        guard ready else { return }
        cancelStroke()
        if touchOnly {
            if trackpad { beginTouch(point) }
            return
        }
        let key = model == .touch ? RemoteButton.select : Clickpad.button(at: point)
        padButton = key
        guard trackpad else {
            down(key)
            return
        }
        // The ring is also touch sensitive. Briefly defer a click on either
        // surface so a drag can begin without first moving focus or selecting.
        padOrigin = point
        pendingSelect = Task {
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            guard !Task.isCancelled else { return }
            padOrigin = nil
            down(key)
        }
    }

    func padDrag(_ point: CGPoint) {
        if let start = padOrigin {
            guard hypot(start.x - point.x, start.y - point.y) >= 4 else { return }
            cancelSelect()
            padOrigin = nil
            padButton = nil
            beginTouch(start)
        }
        moveTouch(point)
    }

    func padUp() {
        cancelSelect()
        if let key = padButton {
            if padOrigin != nil { down(key) }
            up(key)
        }
        padButton = nil
        padOrigin = nil
        lift()
    }

    func swipe(_ direction: SwipeDirection) {
        guard ready, trackpad, padButton == nil, stroke == nil else { return }
        start(direction.stroke)
    }

    func beginTouch(_ point: CGPoint) {
        guard ready && trackpad else { return }
        cancelStroke()
        start(PadStroke(at: Clickpad.normalized(point)))
    }

    private func start(_ path: PadStroke) {
        stroke = path
        send(.contact(.began, path.position))
        if path.finishing { sample() }
    }

    func moveTouch(_ point: CGPoint) {
        guard stroke != nil else { return }
        stroke?.move(to: Clickpad.normalized(point))
        sample()
    }

    private func sample() {
        guard sampling == nil else { return }
        sampling = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
                guard !Task.isCancelled else { return }
                if let point = stroke?.next() {
                    send(.contact(.moved, point))
                } else {
                    sampling = nil
                    if stroke?.finishing == true { cancelStroke() }
                    return
                }
            }
        }
    }

    func lift() {
        guard stroke != nil else { return }
        stroke?.finish()
        if sampling == nil { cancelStroke() }
    }

    private func cancelStroke() {
        sampling?.cancel()
        sampling = nil
        if let finger { send(.contact(.ended, finger)) }
        stroke = nil
    }
}
