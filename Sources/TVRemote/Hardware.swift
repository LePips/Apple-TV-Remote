import Foundation

/// The narrow hardware button and its larger hover target share one action.
struct SideButton {
    let key: RemoteButton
    let frame: CGRect
    let symbol: String

    var target: CGRect {
        CGRect(x: frame.maxX + 10, y: frame.midY - 32, width: 64, height: 64)
    }

    func contains(_ point: CGPoint) -> Bool {
        frame.contains(point) || target.contains(point)
    }
}

/// Front-view geometry in design points. Rendering, pointer hit testing and
/// accessibility all use the same control locations.
enum RemoteModel: String, CaseIterable {
    case clickpad, touch

    var displayName: String {
        switch self {
        case .touch: "Siri Remote (1st generation)"
        case .clickpad: "Siri Remote (4th generation)"
        }
    }

    var size: CGSize {
        switch self {
        case .clickpad: CGSize(width: 287, height: 1098)
        case .touch: CGSize(width: 286, height: 935)
        }
    }

    var sideButtons: [SideButton] {
        switch self {
        case .clickpad:
            [SideButton(key: .siri, frame: CGRect(x: 269, y: 171, width: 18, height: 120), symbol: "mic.fill")]
        case .touch: []
        }
    }

    // Reserve space outside the body so showing a button never shifts the pad.
    var canvasWidth: CGFloat {
        sideButtons.map(\.target.maxX).max() ?? size.width
    }

    var surface: CGRect {
        switch self {
        case .clickpad: CGRect(x: 16, y: 104, width: 251, height: 251)
        case .touch: CGRect(x: 0, y: 0, width: 286, height: 290)
        }
    }

    var controls: [(RemoteButton, CGRect)] {
        frontControls + sideButtons.map { ($0.key, $0.frame) }
    }

    var frontControls: [(RemoteButton, CGRect)] {
        func circle(_ x: CGFloat, _ y: CGFloat, _ diameter: CGFloat = 100) -> CGRect {
            CGRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter)
        }
        switch self {
        case .clickpad:
            return [
                (.power, circle(226, 56, 49)),
                (.back, circle(81, 415)), (.home, circle(202, 415)),
                (.play, circle(81, 534)), (.mute, circle(81, 653)),
                (.louder, CGRect(x: 154, y: 484, width: 96, height: 110)),
                (.quieter, CGRect(x: 154, y: 594, width: 96, height: 109))
            ]
        case .touch:
            return [
                (.back, circle(80, 349, 98)), (.home, circle(205, 349, 98)),
                (.siri, circle(80, 469, 98)), (.play, circle(80, 590, 98)),
                (.louder, CGRect(x: 160, y: 420, width: 90, height: 110)),
                (.quieter, CGRect(x: 160, y: 530, width: 90, height: 109))
            ]
        }
    }

    func key(at point: CGPoint) -> RemoteButton? {
        if let side = sideButtons.first(where: { $0.contains(point) }) { return side.key }
        return frontControls.first { _, rect in
            if rect.width == rect.height {
                return hypot(rect.midX - point.x, rect.midY - point.y) <= rect.width / 2 + 4
            }
            return rect.contains(point)
        }?.0
    }

    func isPad(_ point: CGPoint) -> Bool {
        if self == .touch { return surface.contains(point) }
        return hypot(point.x - surface.midX, point.y - surface.midY) <= surface.width / 2
    }

    func padPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - surface.minX) * Clickpad.size / surface.width,
                y: (point.y - surface.minY) * Clickpad.size / surface.height)
    }
}
