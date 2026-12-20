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
    let tiny = size <= 32
    func shape(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    func fill(_ path: NSBezierPath, _ color: Int, _ opacity: CGFloat = 1) {
        paint(color).withAlphaComponent(opacity).setFill()
        path.fill()
    }
    func gradient(_ path: NSBezierPath, _ colors: [Int], angle: CGFloat = 90) {
        NSGradient(colors: colors.map(paint))!.draw(in: path, angle: angle)
    }
    func halo(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ hex: Int, _ alpha: CGFloat) {
        let colors = [paint(hex).withAlphaComponent(alpha), paint(hex).withAlphaComponent(0)]
        NSGradient(colors: colors)!.draw(fromCenter: CGPoint(x: x, y: y), radius: 0,
                                          toCenter: CGPoint(x: x, y: y), radius: radius, options: [])
    }
    func shadow(_ path: NSBezierPath, blur: CGFloat, offset: CGFloat) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: offset * scale), blur: blur * scale,
                      color: NSColor.black.withAlphaComponent(0.58).cgColor)
        fill(path, 0x18172b)
        ctx.restoreGState()
    }
    let tile = shape(100, 100, 824, 824, 186)
    shadow(tile, blur: 24, offset: -11)
    gradient(tile, [0x101434, 0x272056, 0x5f4ac0], angle: 68)
    ctx.saveGState()
    tile.addClip()
    halo(168, 725, 680, 0x744aff, 0.94)
    halo(816, 299, 485, 0xb126ff, 0.68)
    halo(383, 210, 420, 0x007aff, 0.32)
    if !tiny {
        NSColor.white.withAlphaComponent(0.22).setStroke()
        tile.lineWidth = 10
        tile.stroke()
    }
    ctx.restoreGState()

    // A silver display with a camera notch, a recessed lip and a thin aluminium base.
    let lid = shape(204, 328, 578, 394, 39)
    shadow(lid, blur: 38, offset: -18)
    gradient(lid, [0xabb4cc, 0xfafcff, 0xc4c7df, 0xfafaff], angle: 18)
    let inset: CGFloat = tiny ? 36 : 8
    fill(shape(204 + inset, 328, 578 - 2 * inset, 394 - inset, 32), 0x0a0a1b)
    let screen = tiny ? shape(242, 350, 506, 335, 12) : shape(229, 353, 528, 344, 17)
    gradient(screen, [0x20105f, 0x4122cb, 0x090c40], angle: 62)
    ctx.saveGState()
    screen.addClip()
    halo(321, 666, 356, 0x0075ff, 0.92)
    halo(682, 458, 332, 0xe511d9, 0.89)
    // Two continuous light trails in the Mac wallpaper.
    func sweep(_ offset: CGFloat, _ colors: [Int], _ edge: Int) {
        let wave = NSBezierPath()
        wave.move(to: CGPoint(x: 197, y: 553 + offset))
        wave.curve(to: CGPoint(x: 513, y: 539 + offset),
                   controlPoint1: CGPoint(x: 352, y: 370 + offset),
                   controlPoint2: CGPoint(x: 423, y: 434 + offset))
        wave.curve(to: CGPoint(x: 820, y: 665 + offset),
                   controlPoint1: CGPoint(x: 638, y: 685 + offset),
                   controlPoint2: CGPoint(x: 715, y: 728 + offset))
        wave.line(to: CGPoint(x: 820, y: 300))
        wave.line(to: CGPoint(x: 197, y: 300))
        wave.close()
        gradient(wave, colors, angle: 54)
        paint(edge).withAlphaComponent(0.8).setStroke()
        wave.lineWidth = tiny ? 12 : 4
        wave.stroke()
    }
    sweep(22, [0x19d9ff, 0x3765ff, 0xc297ff, 0xff64ed], 0xacecff)
    sweep(-43, [0x171063, 0x351ddb, 0x9f14f4, 0xf91ba7], 0xe19dff)
    if !tiny { fill(shape(445, 677, 96, 40, 10), 0x0a0a1b) }
    ctx.restoreGState()
    let base = NSBezierPath()
    base.move(to: CGPoint(x: 155, y: 337))
    base.line(to: CGPoint(x: 830, y: 337))
    base.curve(to: CGPoint(x: 765, y: 283), controlPoint1: CGPoint(x: 830, y: 300),
               controlPoint2: CGPoint(x: 800, y: 283))
    base.line(to: CGPoint(x: 220, y: 283))
    base.curve(to: CGPoint(x: 155, y: 337), controlPoint1: CGPoint(x: 185, y: 283),
               controlPoint2: CGPoint(x: 155, y: 300))
    base.close()
    shadow(base, blur: 28, offset: -14)
    gradient(base, tiny ? [0xcdd7f6, 0xffffff] : [0x6a708d, 0xe1e7f7, 0xffffff])
    if !tiny {
        fill(shape(427, 320, 132, 17, 8), 0x8c94b1)
        fill(shape(428, 329, 130, 8, 0), 0x8c94b1)
    }

    // Keep the thermometer a single silhouette at Finder's smallest icon sizes.
    let x: CGFloat = 730
    let center: CGFloat = 334
    func thermometer(_ radius: CGFloat, _ stem: CGFloat, _ top: CGFloat) -> NSBezierPath {
        let outline = NSBezierPath()
        let a = asin(stem / radius) * 180 / CGFloat.pi
        outline.appendArc(withCenter: CGPoint(x: x, y: center), radius: radius,
                          startAngle: 90 + a, endAngle: 450 - a)
        outline.appendArc(withCenter: CGPoint(x: x, y: top - stem), radius: stem,
                          startAngle: 0, endAngle: 180)
        outline.close()
        return outline
    }
    let glass = thermometer(tiny ? 139 : 126, tiny ? 91 : 77, 823)
    shadow(glass, blur: 28, offset: -9)
    gradient(glass, [0xc8d6ff, 0xffffff, 0xfff8ff, 0xe6ddfc], angle: 12)
    if !tiny {
        fill(thermometer(97, 43, 791), 0xd9dbef)
        fill(thermometer(91, 36, 785), 0x35204d)
    }
    let mercury = thermometer(tiny ? 86 : 82, tiny ? 39 : 26, 669)
    gradient(mercury, [0xe60051, 0xff3037, 0xff7515, 0xffba2f])
    if !tiny {
        ctx.saveGState()
        mercury.addClip()
        halo(701, 380, 92, 0xffad69, 0.94)
        halo(749, 280, 89, 0xc40048, 0.67)
        fill(shape(715, 431, 8, 220, 4), 0xffffff, 0.38)
        fill(NSBezierPath(ovalIn: CGRect(x: 683, y: 358, width: 28, height: 18)), 0xffffff, 0.8)
        ctx.restoreGState()
        for i in 0..<6 {
            let width: CGFloat = i.isMultiple(of: 2) ? 21 : 12
            fill(shape(799 - width, CGFloat(477 + i * 43), width, 7, 3.5), 0x543968)
        }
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
