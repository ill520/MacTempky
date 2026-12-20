import AppKit
import CoreText

// Center the visible Apple glyph independently of the font's baseline and margins.
func drawApple(in screen: CGRect, height: CGFloat, context: CGContext) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\u{F8FF}", attributes: [
        .font: NSFont.systemFont(ofSize: 256), .foregroundColor: NSColor.white
    ]))
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    let scale = height / ink.height
    context.saveGState()
    context.translateBy(x: screen.midX - ink.midX * scale, y: screen.midY - ink.midY * scale)
    context.scaleBy(x: scale, y: scale)
    context.textMatrix = .identity
    context.textPosition = .zero
    CTLineDraw(line, context)
    context.restoreGState()
}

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
    NSColor.black.setFill()
    tile.fill()

    let small = size <= 32
    let weight: CGFloat = size == 16 ? 52 : (small ? 39 : 30)
    NSColor.white.setStroke()
    NSColor.white.setFill()
    func stroke(_ path: NSBezierPath) {
        path.lineWidth = weight
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        path.stroke()
    }

    // The laptop and thermometer share the same line weight and negative space.
    let screen = CGRect(x: 214, y: 354, width: 402, height: 382)
    let laptop = NSBezierPath()
    laptop.move(to: CGPoint(x: screen.minX, y: screen.minY))
    laptop.appendArc(withCenter: CGPoint(x: screen.minX + 48, y: screen.maxY - 48),
                     radius: 48, startAngle: 180, endAngle: 90, clockwise: true)
    laptop.appendArc(withCenter: CGPoint(x: screen.maxX - 48, y: screen.maxY - 48),
                     radius: 48, startAngle: 90, endAngle: 0, clockwise: true)
    laptop.line(to: CGPoint(x: screen.maxX, y: small ? 504 : 460))
    stroke(laptop)
    drawApple(in: screen, height: small ? 252 : 264, context: ctx)
    let base = NSBezierPath()
    base.move(to: CGPoint(x: small ? 560 : 586, y: screen.minY))
    base.line(to: CGPoint(x: 170, y: screen.minY))
    base.curve(to: CGPoint(x: 248, y: 274), controlPoint1: CGPoint(x: 170, y: 308),
               controlPoint2: CGPoint(x: 202, y: 274))
    base.line(to: CGPoint(x: small ? 560 : 586, y: 274))
    stroke(base)

    let center = CGPoint(x: 752, y: 350)
    let bulb: CGFloat = small ? 100 : 96
    let stem: CGFloat = small ? 58 : 50
    let angle = asin(stem / bulb) * 180 / CGFloat.pi
    let thermometer = NSBezierPath()
    thermometer.appendArc(withCenter: center, radius: bulb, startAngle: 90 + angle, endAngle: 450 - angle)
    thermometer.appendArc(withCenter: CGPoint(x: center.x, y: 712), radius: stem,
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
