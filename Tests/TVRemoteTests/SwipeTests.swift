import Foundation
import Testing
@testable import TVRemote

@Test(arguments: RemoteModel.allCases)
func optionSwipeTracksThePointerWithoutClicking(_ model: RemoteModel) {
    var input = PadInput.idle
    let center = CGPoint(x: model.surface.midX, y: model.surface.midY)
    let edge = CGPoint(x: model.surface.maxX - 3, y: center.y)
    #expect(input.hover(at: center, optionHeld: false, on: model) == nil)
    #expect(input.hover(at: center, optionHeld: true, on: model) == .begin(CGPoint(x: 112, y: 112)))
    #expect(input.hover(at: edge, optionHeld: true, on: model) == .move(model.padPoint(edge)))
    #expect(input.hover(at: edge, optionHeld: false, on: model) == .lift)
    #expect(input.hover(at: edge, optionHeld: false, on: model) == nil)
    #expect(input == .idle)
}

@Test(arguments: RemoteModel.allCases)
func holdingOptionAcrossPadBoundariesStartsSeparateSwipes(_ model: RemoteModel) {
    var input = PadInput.idle
    let edge = CGPoint(x: model.surface.midX, y: model.surface.minY + 5)
    let outside = model == .clickpad ? CGPoint(x: 25, y: 110) : CGPoint(x: 80, y: 349)
    #expect(input.hover(at: outside, optionHeld: true, on: model) == nil)
    #expect(input.hover(at: edge, optionHeld: true, on: model) == .begin(model.padPoint(edge)))
    #expect(input.hover(at: outside, optionHeld: true, on: model) == .lift)
    #expect(input.hover(at: edge, optionHeld: true, on: model) == .begin(model.padPoint(edge)))
    #expect(input.hover(at: nil, optionHeld: true, on: model) == .lift)
    #expect(input == .idle)
}

@Test(arguments: [PadInput.drag, .scroll])
func holdingOptionDoesNotTakeOverAnotherGesture(_ gesture: PadInput) {
    var input = gesture
    #expect(input.hover(at: CGPoint(x: 140, y: 200), optionHeld: true, on: .clickpad) == nil)
    #expect(input.hover(at: nil, optionHeld: false, on: .clickpad) == nil)
    #expect(input == gesture)
}

@Test(arguments: SwipeDirection.allCases)
func nativeSwipesHaveOrderedContactSamples(_ direction: SwipeDirection) {
    var path = direction.stroke
    let expected = path.target
    let start = path.position
    var points: [CGPoint] = [start]
    while let sample = path.next() { points.append(sample) }
    #expect(path.finishing)
    #expect(points.count >= 8)
    #expect(points.last == expected)
    #expect(path.next() == nil)
    for (a, b) in zip(points, points.dropFirst()) {
        switch direction {
        case .left:  #expect(b.x < a.x && b.y == a.y)
        case .right: #expect(b.x > a.x && b.y == a.y)
        case .up:    #expect(b.y < a.y && b.x == a.x)
        case .down:  #expect(b.y > a.y && b.x == a.x)
        }
    }
}

@Test func dragFinishesAfterItsLastSample() {
    var path = PadStroke(at: CGPoint(x: 0.1, y: 0.1))
    let end = CGPoint(x: 0.9, y: 0.9)
    path.move(to: end)
    path.finish()
    path.move(to: .zero)
    var count = 0
    while let point = path.next() {
        #expect(point.x == point.y)
        count += 1
    }
    #expect(count == 12)
    #expect(path.position == end)
}

@Test func movementCanReverseWithoutReplayingOldSamples() {
    var path = PadStroke(at: CGPoint(x: 0.5, y: 0.5))
    #expect(path.next() == nil)
    path.move(to: CGPoint(x: 1, y: 0.5))
    let first = path.next()!
    #expect(first.x > 0.5)
    path.move(to: CGPoint(x: 0.1, y: 0.5))
    #expect(path.next()!.x < first.x)
    while path.next() != nil {}
    #expect(path.position == CGPoint(x: 0.1, y: 0.5))
}

@Test func onlyArrowKeysCanBecomeSwipeShortcuts() {
    #expect(SwipeDirection(arrow: .left) == .left)
    #expect(SwipeDirection(arrow: .right) == .right)
    #expect(SwipeDirection(arrow: .up) == .up)
    #expect(SwipeDirection(arrow: .down) == .down)
    #expect(SwipeDirection(arrow: .select) == nil)
}
