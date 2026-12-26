// Optional asset rebuild. Run swift Packaging/GenerateIcon.swift from the repository root.
import AppKit

func color(_ rgb: Int) -> NSColor {
    let components = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
    return NSColor(srgbRed: components[0], green: components[1], blue: components[2], alpha: 1)
}

func gradient(_ path: NSBezierPath, _ start: Int, _ end: Int, _ angle: CGFloat = -90) {
    NSGradient(starting: color(start), ending: color(end))!.draw(in: path, angle: angle)
}

func disk(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
}

func drawIcon(size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
    let context = NSGraphicsContext.current!.cgContext
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 512, y: 512)

    let tile = NSBezierPath(roundedRect: NSRect(x: -412, y: -412, width: 824, height: 824),
                            xRadius: 186, yRadius: 186)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 20 * scale,
                      color: NSColor.black.withAlphaComponent(0.3).cgColor)
    color(0x121C36).setFill()
    tile.fill()
    context.restoreGState()
    gradient(tile, 0x2A4762, 0x08132B, -62)
    tile.lineWidth = 5
    NSColor.white.withAlphaComponent(0.12).setStroke()
    tile.stroke()

    context.rotate(by: -.pi / 9)
    let remote = NSBezierPath(roundedRect: NSRect(x: -182, y: -310, width: 364, height: 620),
                              xRadius: 116, yRadius: 116)
    context.saveGState()
    context.translateBy(x: 0, y: -12)
    context.setShadow(offset: CGSize(width: 8 * scale, height: -20 * scale), blur: 26 * scale,
                      color: NSColor.black.withAlphaComponent(0.5).cgColor)
    color(0x38938F).setFill()
    remote.fill()
    context.restoreGState()
    gradient(remote, 0xD8FFF2, 0x59DECA, -65)
    remote.lineWidth = 5
    NSColor.white.withAlphaComponent(0.45).setStroke()
    remote.stroke()

    gradient(disk(0, 126, 145), 0x0B1929, 0x243B50)
    gradient(disk(0, 126, 83), 0xAAFFED, 0x5FDEC8)
    if size >= 48 {
        color(0xCBFFF4).setFill()
        for (x, y) in [(0, 240), (114, 126), (0, 12), (-114, 126)] {
            disk(CGFloat(x), CGFloat(y), 10).fill()
        }
    }

    for x in [-81, 81] {
        gradient(disk(CGFloat(x), -145, 65), 0x283F50, 0x0E1F33)
    }
    if size >= 48 {
        color(0xEEFFFB).set()
        let back = NSBezierPath()
        back.move(to: NSPoint(x: -71, y: -118))
        back.line(to: NSPoint(x: -98, y: -145))
        back.line(to: NSPoint(x: -71, y: -172))
        back.lineCapStyle = .round
        back.lineJoinStyle = .round
        back.lineWidth = 15
        back.stroke()
        let play = NSBezierPath()
        play.move(to: NSPoint(x: 44, y: -118))
        play.line(to: NSPoint(x: 80, y: -145))
        play.line(to: NSPoint(x: 44, y: -172))
        play.fill()
        for x in [86, 106] {
            NSBezierPath(roundedRect: NSRect(x: CGFloat(x), y: -171, width: 12, height: 52),
                         xRadius: 4, yRadius: 4).fill()
        }
    }
    return bitmap.representation(using: .png, properties: [:])!
}

let files = FileManager.default
let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
try files.createDirectory(at: folder, withIntermediateDirectories: false)
defer { try? files.removeItem(at: folder) }
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try drawIcon(size: size * scale).write(to: folder.appendingPathComponent(name))
    }
}

let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", folder.path, "-o", "Packaging/Remote.icns"]
try tool.run()
tool.waitUntilExit()
if tool.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
