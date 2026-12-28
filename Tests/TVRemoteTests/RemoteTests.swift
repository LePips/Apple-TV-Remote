import Foundation
import Testing
@testable import TVRemote

@Test func mapsToNativeRemoteEvents() {
    let codes = RemoteButton.allCases.map { $0.hid.page << 16 | $0.hid.usage }
    #expect(Set(codes).count == 19)
    #expect(RemoteButton.allCases.allSatisfy { $0.hid.page != 7 })
    #expect(RemoteButton.select.hid.usage == 0x41)
    #expect(RemoteButton.back.hid.usage == 0x86)
    #expect(RemoteButton.play.hid.usage == 0xcd)
    #expect(RemoteButton.home.hid.usage == 0x60)
    #expect(RemoteButton.numbers.hid.page == 12)
    #expect(RemoteButton.colors.hid.page == 1)
}

@Test func keyboardShortcuts() {
    #expect([123, 124, 125, 126].compactMap(RemoteButton.key) == [.left, .right, .down, .up])
    #expect(RemoteButton.key(36) == .select)
    #expect(RemoteButton.key(53) == .back)
    #expect(RemoteButton.key(49) == .play)
    #expect(RemoteButton.key(4) == .home)
    #expect(RemoteButton.key(0) == nil)
}

@Test func clickpadRegions() {
    let middle = Clickpad.size / 2
    #expect(Clickpad.button(at: CGPoint(x: middle, y: middle)) == .select)
    #expect(Clickpad.button(at: CGPoint(x: middle, y: 10)) == .up)
    #expect(Clickpad.button(at: CGPoint(x: middle, y: Clickpad.size - 10)) == .down)
    #expect(Clickpad.button(at: CGPoint(x: 15, y: middle + 12)) == .left)
    #expect(Clickpad.button(at: CGPoint(x: Clickpad.size - 15, y: middle - 12)) == .right)
}

@Test func dragIsClampedOutsidePad() {
    let middle = Clickpad.size / 2
    #expect(Clickpad.normalized(CGPoint(x: middle, y: middle)) == CGPoint(x: 0.5, y: 0.5))
    #expect(Clickpad.normalized(CGPoint(x: -1, y: 500)) == CGPoint(x: 0, y: 1))
}

@Test func requiresExplicitChoiceIfMultipleSimulatorsAreRunning() {
    let a = Destination(id: "A", name: "Apple TV", version: "27.2")
    let b = Destination(id: "B", name: "Apple TV", version: "27.3")
    #expect(Destination.choose([], preferred: nil) == nil)
    #expect(Destination.choose([a], preferred: nil) == a)
    #expect(Destination.choose([a, b], preferred: nil) == nil)
    #expect(Destination.choose([a, b], preferred: "C") == nil)
    #expect(Destination.choose([a, b], preferred: "B") == b)
}

@Test func hardwareButtonsMatchEachModelAtEverySize() {
    for model in RemoteModel.allCases {
        for width: CGFloat in [140, 170, 200] {
            let scale = width / model.size.width
            for (key, frame) in model.controls {
                let center = CGPoint(x: (frame.midX * scale).rounded() / scale,
                                     y: (frame.midY * scale).rounded() / scale)
                #expect(model.key(at: center) == key)
                #expect(!model.isPad(center))
            }
        }
    }
    #expect(RemoteModel.clickpad.key(at: CGPoint(x: 284, y: 228)) == .siri)
    #expect(RemoteModel.clickpad.key(at: CGPoint(x: 202, y: 544)) == .louder)
    #expect(RemoteModel.touch.key(at: CGPoint(x: 205, y: 610)) == .quieter)
    #expect(RemoteModel.touch.key(at: CGPoint(x: 142, y: 780)) == nil)
}

@Test func silverRingAndGlassSurface() {
    let silver = RemoteModel.clickpad
    let glass = RemoteModel.touch
    let points: [(CGFloat, CGFloat, RemoteButton)] = [
        (141, 118, .up), (141, 340, .down), (30, 229, .left), (252, 229, .right), (141, 229, .select)
    ]
    for (x, y, expected) in points {
        let point = CGPoint(x: x, y: y)
        #expect(silver.isPad(point))
        #expect(Clickpad.button(at: silver.padPoint(point)) == expected)
    }
    #expect(!silver.isPad(CGPoint(x: 25, y: 110)))
    #expect(glass.isPad(CGPoint(x: 25, y: 110)))
    #expect(!glass.isPad(CGPoint(x: 80, y: 349)))
}

@Test func sideButtonsHaveAlternateTargetsOutsideTheBody() throws {
    let silver = RemoteModel.clickpad
    let button = try #require(silver.sideButtons.first)
    #expect(button.key == .siri)
    #expect(button.target.minX > silver.size.width)
    #expect(button.target.maxX <= silver.canvasWidth)
    #expect(button.target.midY == button.frame.midY)
    for width: CGFloat in [140, 170, 200] {
        let scale = width / silver.size.width
        #expect(button.target.width * scale >= 30)
        for frame in [button.frame, button.target] {
            let center = CGPoint(x: (frame.midX * scale).rounded() / scale,
                                 y: (frame.midY * scale).rounded() / scale)
            #expect(silver.key(at: center) == .siri)
            #expect(!silver.isPad(center))
        }
    }
    #expect(silver.key(at: CGPoint(x: button.target.midX, y: button.target.maxY + 5)) == nil)
    #expect(RemoteModel.touch.sideButtons.isEmpty)
    #expect(RemoteModel.touch.canvasWidth == RemoteModel.touch.size.width)
    #expect(RemoteModel.touch.key(at: CGPoint(x: 80, y: 469)) == .siri)
}
