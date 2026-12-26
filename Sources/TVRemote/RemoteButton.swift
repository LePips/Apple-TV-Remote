import Foundation

enum RemoteButton: String, CaseIterable, Sendable {
    case up = "Up", down = "Down", left = "Left", right = "Right"
    case select = "Select", back = "Back", play = "Play/Pause", home = "TV/Home"
    case power = "Power", siri = "Siri", mute = "Mute"
    case louder = "Volume Up", quieter = "Volume Down"
    case pageUp = "Page Up", pageDown = "Page Down", guide = "Guide"
    case provider = "TV Provider", numbers = "123", colors = "Four Colors"

    // HID usage page and usage. Arrows and Return on the keyboard page
    // move focus but can reach the app as UIKey instead of a remote UIPress.
    var hid: (page: UInt32, usage: UInt32) {
        switch self {
        case .up:       (1, 0x8c)
        case .down:     (1, 0x8d)
        case .left:     (1, 0x8b)
        case .right:    (1, 0x8a)
        case .select:   (12, 0x41)
        case .back:     (1, 0x86)
        case .play:     (12, 0xcd)
        case .home:     (12, 0x60)
        case .power:    (12, 0x30)
        case .siri:     (12, 0xcf)
        case .mute:     (12, 0xe2)
        case .louder:   (12, 0xe9)
        case .quieter:  (12, 0xea)
        case .pageUp:   (12, 0x9c)
        case .pageDown: (12, 0x9d)
        case .guide:    (12, 0x8d)
        case .provider: (12, 0x89)
        case .numbers:  (12, 0x84)
        case .colors:   (1, 0x84)
        }
    }

    static func key(_ code: UInt16) -> Self? {
        switch code {
        case 123: .left
        case 124: .right
        case 125: .down
        case 126: .up
        case 36, 76: .select
        case 53, 51: .back
        case 49: .play
        case 4: .home
        case 116: .pageUp
        case 121: .pageDown
        default: nil
        }
    }
}

enum Clickpad {
    static let size: CGFloat = 224
    static let centerSize: CGFloat = 126

    static func button(at point: CGPoint) -> RemoteButton {
        let dx = point.x - size / 2
        let dy = point.y - size / 2
        if hypot(dx, dy) <= centerSize / 2 { return .select }
        if abs(dx) > abs(dy) { return dx > 0 ? .right : .left }
        return dy > 0 ? .down : .up
    }

    static func normalized(_ point: CGPoint) -> CGPoint {
        CGPoint(x: max(0, min(1, point.x / size)), y: max(0, min(1, point.y / size)))
    }
}

struct Destination: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let version: String

    static func choose(_ devices: [Self], preferred: String?) -> Self? {
        if let match = devices.first(where: { $0.id == preferred }) { return match }
        return devices.count == 1 ? devices.first : nil
    }
}
