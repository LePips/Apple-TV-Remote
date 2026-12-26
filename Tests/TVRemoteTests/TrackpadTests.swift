import Foundation
import SimulatorInput
import Testing
@testable import TVRemote

private func contact(_ x: CGFloat, _ y: CGFloat, id: Int32 = 1) -> TVPadFrame {
    var frame = TVPadFrame()
    frame.count = 1
    frame.firstID = id
    frame.first = CGPoint(x: x, y: y)
    return frame
}

@Test func trackpadMapsSensorCoordinatesWithoutPointerLocation() {
    var input = TrackpadGesture()
    #expect(input.consume(contact(0, 1), blocked: false) == .begin(.zero))
    let center = CGPoint(x: Clickpad.size / 2, y: Clickpad.size / 2)
    #expect(input.consume(contact(0.5, 0.5), blocked: false) == .move(center))
    #expect(input.consume(contact(0.5, 0.5), blocked: false) == nil)
    let bottom = CGPoint(x: Clickpad.size, y: Clickpad.size)
    #expect(input.consume(contact(1, 0), blocked: false) == .move(bottom))
    #expect(input.consume(TVPadFrame(), blocked: false) == .lift)
    #expect(input.consume(TVPadFrame(), blocked: false) == nil)
}

@Test func touchInterruptionsWaitForLift() {
    var input = TrackpadGesture()
    let f = contact(0.5, 0.5)
    #expect(input.consume(f, blocked: true) == nil)
    #expect(input.consume(f, blocked: false) == nil)
    #expect(input.consume(TVPadFrame(), blocked: false) == nil)
    #expect(input.consume(f, blocked: false) != nil)
    #expect(input.interrupt() == .lift)
    #expect(input.consume(f, blocked: false) == nil)
    #expect(input.consume(TVPadFrame(), blocked: false) == nil)
    #expect(input.consume(f, blocked: false) != nil)
    #expect(input.consume(f, blocked: true) == .lift)
}

@Test func twoFingersNeverJumpBetweenContacts() {
    var input = TrackpadGesture()
    _ = input.consume(contact(0, 0), blocked: false)
    var pair = contact(1, 1, id: 2)
    pair.count = 2
    pair.secondID = 1
    pair.second = CGPoint(x: 0.25, y: 0.5)
    #expect(input.consume(pair, blocked: false) == .move(CGPoint(x: Clickpad.size/4, y: Clickpad.size/2)))
    #expect(input.consume(contact(1, 1, id: 2), blocked: false) == .lift)
    #expect(input.consume(pair, blocked: false) == nil)
}

@Test func ignoreSystemGesturesUntilAllFingersLift() {
    var input = TrackpadGesture()
    _ = input.consume(contact(0, 1), blocked: false)
    var frame = TVPadFrame()
    frame.count = 3
    #expect(input.consume(frame, blocked: false) == .lift)
    #expect(input.consume(contact(0.2, 0.7), blocked: false) == nil)
    _ = input.consume(TVPadFrame(), blocked: false)
    #expect(input.consume(contact(0, 1), blocked: false) == .begin(.zero))
}

@Test func existingModelPreferencesKeepTheirGeneration() {
    #expect(RemoteModel(rawValue: "touch")?.displayName == "Siri Remote (1st generation)")
    #expect(RemoteModel(rawValue: "clickpad")?.displayName == "Siri Remote (4th generation)")
}
