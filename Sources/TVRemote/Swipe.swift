import Foundation

enum PadAction: Equatable {
    case begin(CGPoint), move(CGPoint), lift

    @MainActor func send(to remote: Remote) {
        switch self {
        case .begin(let point): remote.beginTouch(point)
        case .move(let point): remote.moveTouch(point)
        case .lift: remote.lift()
        }
    }
}

/// Only one pointer gesture can own the simulator's contact at a time.
enum PadInput {
    case idle, option, drag, scroll

    mutating func hover(at point: CGPoint?, optionHeld: Bool, on model: RemoteModel) -> PadAction? {
        guard self == .idle || self == .option else { return nil }
        guard optionHeld, let point, model.isPad(point) else {
            guard self == .option else { return nil }
            self = .idle
            return .lift
        }
        let position = model.padPoint(point)
        if self == .option { return .move(position) }
        self = .option
        return .begin(position)
    }
}

enum SwipeDirection: String, CaseIterable {
    case up, down, left, right

    init?(arrow: RemoteButton) {
        switch arrow {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        default: return nil
        }
    }

    // A short, centered flick. Positive Y goes down on both remote surfaces.
    var stroke: PadStroke {
        let dx: CGFloat = self == .left ? -0.16 : self == .right ? 0.16 : 0
        let dy: CGFloat = self == .up ? -0.16 : self == .down ? 0.16 : 0
        var path = PadStroke(at: CGPoint(x: 0.5 - dx, y: 0.5 - dy))
        path.move(to: CGPoint(x: 0.5 + dx, y: 0.5 + dy))
        path.finish()
        return path
    }
}

/// Resample sparse mouse or wheel movement so even a single large delta
/// produces a sequence of timestamped trackpad positions before the lift.
struct PadStroke {
    private(set) var position: CGPoint
    private(set) var target: CGPoint
    private(set) var finishing = false
    private var steps = 0

    init(at start: CGPoint) {
        position = start
        target = start
    }

    mutating func move(to destination: CGPoint) {
        guard !finishing, destination != target else { return }
        target = destination
        let distance = hypot(target.x - position.x, target.y - position.y)
        // At 10 ms per sample this bounds the delay for a full-pad jump at
        // 120 ms. Normal high-frequency input needs only one step.
        steps = min(12, Int(ceil(distance * 25)))
    }

    mutating func finish() { finishing = true }

    mutating func next() -> CGPoint? {
        guard steps > 0 else { return nil }
        if steps == 1 {
            position = target
        } else {
            position.x += (target.x - position.x) / CGFloat(steps)
            position.y += (target.y - position.y) / CGFloat(steps)
        }
        steps -= 1
        return position
    }
}
