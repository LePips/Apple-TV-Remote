import CoreGraphics
import SimulatorInput

/// Keep following the initial finger if a second finger lands. A change in
/// the order of the sensor's contact list must not cause a jump across tvOS.
struct TrackpadGesture {
    enum Action: Equatable {
        case begin(CGPoint), move(CGPoint), lift

        @MainActor func send(to remote: Remote) {
            switch self {
            case .begin(let point): remote.beginTouch(point)
            case .move(let point): remote.moveTouch(point)
            case .lift: remote.lift()
            }
        }
    }

    private var finger: Int32?
    private var waitForLift = false
    private var previous: CGPoint?

    mutating func consume(_ frame: TVPadFrame, blocked: Bool) -> Action? {
        if frame.count == 0 {
            waitForLift = false
            return end()
        }
        if blocked || frame.count > 2 || waitForLift {
            waitForLift = true
            return end()
        }
        let contact: CGPoint
        if finger == nil || frame.firstID == finger {
            contact = frame.first
        } else if frame.count == 2 && frame.secondID == finger {
            contact = frame.second
        } else {
            waitForLift = true
            return end()
        }
        // Mac sensor coordinates start at the lower left. tvOS uses the upper left.
        let point = CGPoint(x: contact.x * Clickpad.size, y: (1 - contact.y) * Clickpad.size)
        guard point != previous else { return nil }
        previous = point
        if finger == nil {
            finger = frame.firstID
            return .begin(point)
        }
        return .move(point)
    }

    mutating func interrupt() -> Action? {
        if finger != nil { waitForLift = true }
        return end()
    }

    private mutating func end() -> Action? {
        guard finger != nil else { return nil }
        finger = nil
        previous = nil
        return .lift
    }
}
