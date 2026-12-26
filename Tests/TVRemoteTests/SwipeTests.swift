import Foundation
import Testing
@testable import TVRemote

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
