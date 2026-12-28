import AppKit

/// The face handles presses for both targets, including holding a button down.
@MainActor
final class SideButtonView: NSImageView {
    let button: SideButton
    private var buttonState: (opacity: CGFloat, pressed: Bool) = (0, false)

    init(_ button: SideButton, frame: CGRect) {
        self.button = button
        super.init(frame: frame)
        setAccessibilityElement(false)
        image = NSImage(systemSymbolName: button.symbol, accessibilityDescription: nil)
        symbolConfiguration = .init(pointSize: frame.height * 0.44, weight: .medium)
        contentTintColor = .white
        wantsLayer = true
        layer?.cornerRadius = frame.height / 2
        layer?.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor
        layer?.borderWidth = 0.8
        alphaValue = 0
    }

    required init?(coder: NSCoder) { fatalError("Use init(_:frame:)") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(visible: Bool, highlighted: Bool, pressed: Bool) {
        let opacity: CGFloat = pressed || highlighted ? 1 : visible ? 0.72 : 0
        // Mouse moves and contact samples can arrive faster than the fade.
        guard buttonState != (opacity, pressed) else { return }
        buttonState = (opacity, pressed)
        layer?.backgroundColor = NSColor(white: pressed ? 0.06 : 0.18, alpha: 1).cgColor
        NSAnimationContext.runAnimationGroup { context in
            context.duration = pressed || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
            animator().alphaValue = opacity
        }
    }
}

/// Draw the hardware at the backing resolution, including the engraved symbols.
@MainActor
struct RemoteFace {
    let model: RemoteModel
    let pressed: Set<RemoteButton>
    let contact: CGPoint?

    private func gray(_ level: CGFloat) -> NSColor {
        NSColor(white: level / 255, alpha: 1)
    }

    private func shade(_ path: NSBezierPath, _ levels: [CGFloat], diagonal: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let r = path.bounds
        let start = CGPoint(x: diagonal ? r.minX : r.midX, y: r.minY)
        let end = CGPoint(x: diagonal ? r.maxX : r.midX, y: r.maxY)
        NSGradient(colors: levels.map(gray))?.draw(from: start, to: end, options: [])
        NSGraphicsContext.restoreGraphicsState()
    }

    private func stroke(_ path: NSBezierPath, _ color: NSColor, _ width: CGFloat) {
        color.setStroke()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = width
        path.stroke()
    }

    private func pill(_ rect: CGRect) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: rect.width / 2, yRadius: rect.width / 2)
    }

    private func dot(_ center: CGPoint, size: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x - size / 2, y: center.y - size / 2,
                                    width: size, height: size)).fill()
    }

    // A small repeating monochrome grain gives the metal and matte glass their
    // diffuse finish. The pattern is computed once and stays still during drags.
    private static let grain: CGImage = {
        var state: UInt32 = 78
        let bytes = (0..<(160 * 160)).map { _ -> UInt8 in
            state = state &* 1664525 &+ 1013904223
            return UInt8(state >> 24)
        }
        return CGImage(width: 160, height: 160, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: 160, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: CGDataProvider(data: Data(bytes) as CFData)!,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }()

    private func texture(_ path: NSBezierPath, amount: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        path.addClip()
        context.setAlpha(amount)
        context.draw(Self.grain, in: CGRect(x: 0, y: 0, width: 120, height: 120), byTiling: true)
        context.restoreGState()
    }

    func draw() {
        if model == .clickpad { silver() } else { glass() }
        for (key, frame) in model.frontControls {
            switch key {
            case .louder, .quieter, .power: continue
            default: roundButton(key, frame: frame)
            }
        }
        rocker()
        if let contact {
            let surface = model.surface
            NSGraphicsContext.saveGraphicsState()
            if model == .clickpad { NSBezierPath(ovalIn: surface).addClip() }
            else { NSBezierPath(roundedRect: surface, xRadius: 47, yRadius: 47).addClip() }
            dot(CGPoint(x: surface.minX + contact.x * surface.width,
                        y: surface.minY + contact.y * surface.height),
                size: 28, color: .white.withAlphaComponent(0.19))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func silver() {
        for button in model.sideButtons {
            let frame = button.frame
            let cap = CGRect(x: frame.midX, y: frame.minY, width: pressed.contains(button.key) ? 5 : 9, height: frame.height)
            let side = NSBezierPath(roundedRect: cap, xRadius: 4, yRadius: 4)
            shade(side, [233, 180, 220])
            stroke(side, gray(160), 0.7)
        }
        let body = NSBezierPath(roundedRect: CGRect(x: 0.6, y: 0.6, width: 281.5, height: 1096.8),
                                xRadius: 53, yRadius: 53)
        shade(body, [241, 227, 212, 188, 157], diagonal: true)
        texture(body, amount: 0.047)
        stroke(body, .white.withAlphaComponent(0.56), 1.2)
        microphone(x: 141.5, y: 56)
        let power = pill(CGRect(x: 201.5, y: 31.5, width: 49, height: 49))
        shade(power, pressed.contains(.power) ? [164, 203] : [238, 228])
        stroke(power, gray(60), 1.05)
        symbol(.power, at: CGPoint(x: 226, y: 56))

        let outer = NSBezierPath(ovalIn: model.surface)
        shade(outer, [66, 31, 29, 35, 19])
        NSGraphicsContext.saveGraphicsState()
        outer.addClip()
        let highlight = CGPoint(x: 141.5, y: 284)
        NSGradient(starting: gray(102), ending: gray(30).withAlphaComponent(0))?
            .draw(fromCenter: highlight, radius: 5, toCenter: highlight, radius: 70, options: [])
        NSGraphicsContext.restoreGraphicsState()
        texture(outer, amount: 0.02)
        stroke(outer, gray(7), 1.3)
        let ring = NSBezierPath(ovalIn: model.surface.insetBy(dx: 1, dy: 1))
        stroke(ring, .white.withAlphaComponent(0.13), 1)
        let inner = NSBezierPath(ovalIn: model.surface.insetBy(dx: 55, dy: 55))
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 19
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.9)
        shadow.set()
        NSColor.black.setFill()
        inner.fill()
        NSGraphicsContext.restoreGraphicsState()
        shade(inner, pressed.contains(.select) ? [12, 31] : [21, 35, 57])
        texture(inner, amount: 0.015)
        stroke(inner, gray(2), 1.5)
        let marks: [(RemoteButton, CGFloat, CGFloat)] = [
            (.up, 141.5, 118.5), (.down, 141.5, 340.5), (.left, 30.5, 229.5), (.right, 252.5, 229.5)
        ]
        for (key, x, y) in marks {
            if pressed.contains(key) {
                dot(CGPoint(x: x, y: y), size: 24, color: .white.withAlphaComponent(0.2))
            }
            dot(CGPoint(x: x, y: y), size: 5.5, color: gray(249))
        }
    }

    private func glass() {
        let body = NSBezierPath(roundedRect: CGRect(x: 1.3, y: 1.3, width: 283.4, height: 932.4),
                                xRadius: 52, yRadius: 52)
        NSGraphicsContext.saveGraphicsState()
        body.addClip()
        NSColor.black.setFill()
        body.fill()
        let matte = NSBezierPath(rect: CGRect(x: 0, y: 0, width: 286, height: 409))
        gray(pressed.contains(.select) ? 42 : 54).setFill()
        matte.fill()
        texture(matte, amount: 0.035)
        NSGraphicsContext.restoreGraphicsState()
        stroke(body, gray(90), 2.3)
        stroke(body, gray(13), 1.1)
        microphone(x: 143, y: 35)
    }

    private func microphone(x: CGFloat, y: CGFloat) {
        let frame = CGRect(x: x - 9, y: y - 3.5, width: 18, height: 7)
        let slot = NSBezierPath(roundedRect: frame, xRadius: 3.5, yRadius: 3.5)
        shade(slot, [3, 43])
        texture(slot, amount: 0.075)
        stroke(slot, .black.withAlphaComponent(0.45), 0.8)
    }

    private func roundButton(_ key: RemoteButton, frame: CGRect) {
        let isMenu = model == .touch && key == .back
        let active = pressed.contains(key)
        let convex = model == .touch ? [61, 40] as [CGFloat] : [35, 30]
        let concave = model == .touch ? [27, 64] as [CGFloat] : [12, 54]
        let cap = pill(frame)
        shade(cap, active ? [9, 25] : (key == .back && !isMenu || key == .siri ? concave : convex))
        texture(cap, amount: 0.018)
        stroke(cap, gray(4), 1.4)
        let bevel = pill(frame.insetBy(dx: 1.5, dy: 1.5))
        stroke(bevel, .white.withAlphaComponent(active ? 0.045 : 0.12), 0.95)
        if isMenu { stroke(pill(frame.insetBy(dx: 2.9, dy: 2.9)), gray(231), 4.2) }
        symbol(key, at: CGPoint(x: frame.midX, y: frame.midY + (active ? 1.5 : 0)))
    }

    private func rocker() {
        let silver = model == .clickpad
        let rect = silver ? CGRect(x: 154, y: 484, width: 96, height: 219)
                          : CGRect(x: 160, y: 420, width: 90, height: 219)
        let shape = pill(rect)
        let normal: [CGFloat] = silver ? [34, 29] : [48, 34]
        shade(shape, pressed.contains(.louder) ? [9, 39] : pressed.contains(.quieter) ? [39, 9] : normal)
        texture(shape, amount: 0.021)
        stroke(shape, gray(5), 1.25)
        stroke(pill(rect.insetBy(dx: 1.5, dy: 1.5)), .white.withAlphaComponent(0.11), 0.85)
        symbol(.louder, at: CGPoint(x: rect.midX, y: rect.minY + 49.5))
        symbol(.quieter, at: CGPoint(x: rect.midX, y: rect.maxY - 49.5))
    }

    private func symbol(_ key: RemoteButton, at point: CGPoint) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.cgContext.translateBy(x: point.x, y: point.y)
        let ink = key == .power ? gray(21) : gray(pressed.contains(key) ? 166 : 237)
        let line: CGFloat = model == .touch ? 2.5 : 2.25
        func pen(_ points: [CGPoint], width: CGFloat = 2.3) {
            let path = NSBezierPath()
            for (i, point) in points.enumerated() {
                if i == 0 { path.move(to: point) } else { path.line(to: point) }
            }
            stroke(path, ink, width)
        }
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch key {
        case .power:
            let arc = NSBezierPath()
            arc.appendArc(withCenter: .zero, radius: 10.4, startAngle: -54, endAngle: 234)
            stroke(arc, ink, 2.25)
            pen([p(0,-11), p(0,-1)])
        case .back where model == .touch:
            let font = NSFont.systemFont(ofSize: 20.5, weight: .medium)
            let label = NSAttributedString(string: "MENU", attributes: [
                .font: font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 20.5) } ?? font,
                .foregroundColor: ink, .kern: 0.45
            ])
            label.draw(at: p(-label.size().width / 2, -label.size().height / 2))
        case .back:
            pen([p(5,-12.5), p(-8,0), p(5,12.5)], width: 2.8)
        case .home:
            let w: CGFloat = model == .touch ? 31 : 29
            stroke(NSBezierPath(roundedRect: CGRect(x: -w/2, y: -11, width: w, height: 19),
                                xRadius: 1.5, yRadius: 1.5), ink, line)
            pen([p(-5,12.5), p(5,12.5)], width: line)
        case .louder, .quieter:
            pen([p(-11,0), p(11,0)], width: 2.6)
            if key == .louder { pen([p(0,-11), p(0,11)], width: 2.6) }
        case .siri:
            ink.setFill()
            pill(CGRect(x: -5, y: -17, width: 10, height: 23)).fill()
            let mic = NSBezierPath()
            mic.move(to: p(-8.5,-4)); mic.line(to: p(-8.5,1))
            mic.appendArc(withCenter: p(0,1), radius: 8.5, startAngle: 180, endAngle: 0, clockwise: true)
            mic.line(to: p(8.5,-4))
            stroke(mic, ink, 2)
            pen([p(0,10), p(0,16)], width: 2)
            pen([p(-6,16), p(6,16)], width: 2)
        case .play:
            if model == .touch {
                let play = NSBezierPath()
                play.move(to: p(-15,-8)); play.line(to: p(-1,0)); play.line(to: p(-15,8)); play.close()
                ink.setFill()
                play.fill()
                stroke(play, ink, 1.3)
            } else {
                pen([p(-16,-9), p(-0.5,0), p(-16,9), p(-16,-9)], width: 2.15)
            }
            for x: CGFloat in [7, 16] { pen([p(x,-9), p(x,9)], width: line) }
        case .mute:
            pen([p(-12,-12), p(13,13)], width: 2.2)
            pen([p(-9,-3), p(-9,5), p(-3,5), p(6,13)], width: 1.9)
            pen([p(-3,-6), p(6,-13), p(6,3)], width: 1.9)
        default: break
        }
    }
}
