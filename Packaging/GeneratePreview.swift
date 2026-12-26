import AppKit
@main struct Preview {
    @MainActor static func main() throws {
        let w = 828, h = 1280
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        let cg = context.cgContext
        cg.translateBy(x: 0, y: CGFloat(h))
        cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        NSGradient(starting: NSColor(white: 0.94, alpha: 1), ending: NSColor(white: 0.79, alpha: 1))!.draw(in: bounds, angle: 85)
        for style in RemoteModel.allCases {
            cg.saveGState()
            let s: CGFloat = 1.04
            let x: CGFloat = style == .touch ? 73 : 458
            cg.translateBy(x: x, y: (CGFloat(h) - s * style.size.height) / 2)
            cg.scaleBy(x: s, y: s)
            let frame = CGRect(origin: .zero, size: CGSize(width: style.size.width - 5, height: style.size.height)).insetBy(dx: 2, dy: 2)
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.31).cgColor)
            NSColor.gray.setFill()
            NSBezierPath(roundedRect: frame, xRadius: 52, yRadius: 52).fill()
            cg.restoreGState()
            RemoteFace(model: style, pressed: [], contact: nil).draw()
            cg.restoreGState()
        }
        try rep.representation(using: .png, properties: [:])!.write(to:URL(fileURLWithPath:"Remotes.png"))
    }
}
