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
    let tile = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 182, yRadius: 182)
    let indigo = NSColor(srgbRed: 0.23, green: 0.16, blue: 0.53, alpha: 1)
    indigo.setFill()
    tile.fill()

    let small = size <= 32
    let weight: CGFloat = size == 16 ? 58 : (small ? 42 : 33)
    NSColor.white.setStroke()
    NSColor.white.setFill()
    func stroke(_ path: NSBezierPath) {
        path.lineWidth = weight
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        path.stroke()
    }

    // The laptop and thermometer share the same line weight and negative space.
    let laptop = NSBezierPath()
    laptop.move(to: CGPoint(x: 240, y: 377))
    laptop.line(to: CGPoint(x: 240, y: 645))
    laptop.curve(to: CGPoint(x: 288, y: 693), controlPoint1: CGPoint(x: 240, y: 675),
                 controlPoint2: CGPoint(x: 258, y: 693))
    laptop.line(to: CGPoint(x: 534, y: 693))
    laptop.curve(to: CGPoint(x: 582, y: 645), controlPoint1: CGPoint(x: 564, y: 693),
                 controlPoint2: CGPoint(x: 582, y: 675))
    laptop.line(to: CGPoint(x: 582, y: small ? 512 : 476))
    stroke(laptop)
    if !small {
        NSBezierPath(roundedRect: CGRect(x: 366, y: 656, width: 94, height: 38),
                     xRadius: 12, yRadius: 12).fill()
    }
    let base = NSBezierPath()
    base.move(to: CGPoint(x: small ? 532 : 550, y: 377))
    base.line(to: CGPoint(x: 184, y: 377))
    base.curve(to: CGPoint(x: 262, y: 295), controlPoint1: CGPoint(x: 184, y: 330),
               controlPoint2: CGPoint(x: 212, y: 295))
    base.line(to: CGPoint(x: small ? 532 : 560, y: 295))
    stroke(base)

    let center = CGPoint(x: 724, y: 358)
    let bulb: CGFloat = small ? 104 : 99
    let stem: CGFloat = small ? 61 : 54
    let angle = asin(stem / bulb) * 180 / CGFloat.pi
    let thermometer = NSBezierPath()
    thermometer.appendArc(withCenter: center, radius: bulb, startAngle: 90 + angle, endAngle: 450 - angle)
    thermometer.appendArc(withCenter: CGPoint(x: center.x, y: 708), radius: stem,
                          startAngle: 0, endAngle: 180)
    thermometer.close()
    stroke(thermometer)
    if !small {
        let dot: CGFloat = 42
        NSBezierPath(ovalIn: CGRect(x: center.x - dot, y: center.y - dot,
                                     width: 2 * dot, height: 2 * dot)).fill()
        let level = NSBezierPath()
        level.move(to: center)
        level.line(to: CGPoint(x: center.x, y: 569))
        stroke(level)
    }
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
