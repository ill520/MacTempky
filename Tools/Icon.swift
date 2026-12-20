import AppKit

// Build the app icon locally using only vector geometry.
func draw(size: Int, to url: URL) throws {
    let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: canvas)!
    NSGraphicsContext.current = graphics
    let ctx = graphics.cgContext
    let scale = CGFloat(size) / 1024
    ctx.scaleBy(x: scale, y: scale)
    func paint(_ value: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: 1)
    }
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 188, yRadius: 188)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 25 * scale,
                  color: NSColor.black.withAlphaComponent(0.4).cgColor)
    paint(0x11122a).setFill()
    tile.fill()
    ctx.restoreGState()
    NSGradient(starting: paint(0x0a081b), ending: paint(0x353559))!.draw(in: tile, angle: 72)
    paint(0x514e76).setStroke()
    tile.lineWidth = 5
    tile.stroke()
    let bars = [(210, 165, 0x19bbbe, 0x75ffc8), (374, 294, 0xff5b54, 0xffca48),
                (538, 424, 0xfa1956, 0xff71ac), (702, 560, 0x821dff, 0xff18ef)]
    for (x, height, low, high) in bars {
        let shape = NSBezierPath(roundedRect: NSRect(x: x, y: 232, width: 112, height: height),
                                 xRadius: 36, yRadius: 36)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 42 * scale,
                      color: paint(high).withAlphaComponent(0.44).cgColor)
        paint(low).setFill()
        shape.fill()
        ctx.restoreGState()
        NSGradient(starting: paint(low), ending: paint(high))!.draw(in: shape, angle: 85)
    }
    let wire = NSBezierPath()
    wire.move(to: CGPoint(x: 779, y: 758))
    for (x, y) in [(745, 628), (774, 636), (736, 490), (767, 502), (738, 382), (760, 390), (744, 270)] {
        wire.line(to: CGPoint(x: x, y: y))
    }
    NSColor.white.setStroke()
    wire.lineWidth = 15
    wire.lineJoinStyle = .round
    wire.lineCapStyle = .round
    wire.stroke()
    NSGraphicsContext.current = nil
    try canvas.representation(using: .png, properties: [:])!.write(to: url)
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
for n in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = "icon_\(n)x\(n)" + (factor == 1 ? "" : "@2x") + ".png"
        try draw(size: n * factor, to: output.appendingPathComponent(name))
    }
}
