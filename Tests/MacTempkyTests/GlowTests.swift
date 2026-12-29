import AppKit

@MainActor
func runGlowTests() {
    var m = GlowMotion()
    precondition(!m.needsFrames(at: 0) && m.value(at: 0) == nil)
    m.update(45, at: 0)
    precondition(!m.update(45.05, at: 1) && !m.needsFrames(at: 1))
    m.update(115, at: 2)
    precondition(m.electric && m.value(at: 2) == 45)
    precondition(m.intensity(at: 2.2) > 0 && m.value(at: 2.2)! < 80)
    precondition(m.value(at: 2.3)! < 115 && m.value(at: 2.6) == 115)
    m.update(60, at: 3)
    precondition(!m.electric && m.intensity(at: 3) == 0 && m.value(at: 3) == 115)
    precondition(m.value(at: 3.8)! > 60 && !m.needsFrames(at: 4.2))
    let turning = m.value(at: 3.4)!
    m.update(135, at: 3.4)
    precondition(m.value(at: 3.4) == turning)
    var last = turning
    for frame in 1...60 {
        let value = m.value(at: 3.4 + Double(frame) / 60)!
        precondition(value >= last && value <= 130)
        last = value
    }
    precondition(last == 130 && m.intensity(at: 5) == 1 && m.needsFrames(at: 5))
    m.update(80, at: 6)
    precondition(!m.electric)
    m.update(99.99, at: 6.5)
    precondition(!m.electric && m.intensity(at: 6.9) == 0)
    precondition(m.update(100, at: 7))
    precondition(m.electric && m.intensity(at: 7.8) > 0)
    precondition(m.update(99.99, at: 8))
    precondition(!m.electric && m.intensity(at: 8) == 0)
    m.update(-2, at: 9)
    precondition(m.value(at: 9) == 0 && !m.needsFrames(at: 9))
    for missing: Double? in [nil, .nan, .infinity, -.infinity] {
        m.update(110, at: 10)
        m.update(missing, at: 11)
        precondition(m.value(at: 11) == nil && !m.needsFrames(at: 11))
    }

    precondition(Palette.color(130) == Palette.color(145))
    precondition(Palette.color(90).redComponent > 0.95 && Palette.color(90).greenComponent < 0.2)
    for (t, hex) in [(12, 0x74d6ff), (36, 0x32e97d), (50, 0xffbc37), (60, 0xff8e32)] {
        let c = Palette.color(Double(t))
        let rgb = [c.redComponent, c.greenComponent, c.blueComponent].reduce(0) { ($0 << 8) + Int(($1 * 255).rounded()) }
        precondition(rgb == hex)
    }
    for i in 601...900 {
        let t = Double(i) / 10
        let a = Palette.color(t - 0.1), b = Palette.color(t)
        precondition(b.redComponent == 1 && b.greenComponent < a.greenComponent && b.blueComponent <= a.blueComponent)
    }
    for i in 901...1000 {
        let t = Double(i) / 10
        let a = Palette.color(t - 0.1), b = Palette.color(t)
        precondition(b.redComponent < a.redComponent && b.blueComponent > a.blueComponent)
    }
    let red = Palette.color(90), purple = Palette.color(100)
    precondition(red.greenComponent < 0.07 && red.blueComponent < 0.07)
    precondition(purple == Palette.color(130) && purple.blueComponent == 1 && purple.redComponent < 0.8)
    for t in 1...130 {
        let a = Palette.color(Double(t) - 0.001)
        let b = Palette.color(Double(t) + 0.001)
        precondition(abs(a.redComponent - b.redComponent) < 0.001)
        precondition(abs(a.greenComponent - b.greenComponent) < 0.001)
        precondition(abs(a.blueComponent - b.blueComponent) < 0.001)
    }

    func rgba(_ width: Int, _ height: Int, draw: (CGContext) -> Void) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            draw(context)
        }
        return bytes
    }

    // 离屏逐像素检查外框和填充裁剪。前后两帧只有电弧、粒子能变化。
    let width = 26, height = 236
    let rect = CGRect(x: 4, y: 4, width: 18, height: 228)
    @MainActor func pixels(_ temperature: Double?, _ frame: Int = 0) -> [UInt8] {
        let view = GlowView(frame: rect)
        view.update(temperature)
        let shell = view.layer!.sublayers![0]
        let fill = shell.sublayers![0].sublayers![0]
        let bolt = fill.sublayers![0]
        if (temperature ?? 0) >= 100 {
            let arc = bolt.animation(forKey: "contents") as! CAKeyframeAnimation
            precondition(arc.values?.count == 90 && arc.duration == 1.5)
            bolt.contents = arc.values![frame]
        } else {
            precondition(bolt.animation(forKey: "contents") == nil)
        }
        let bytes = rgba(width, height) { context in
            context.translateBy(x: rect.minX, y: rect.minY)
            shell.render(in: context)
        }
        view.setPaused(true)
        precondition(bolt.animation(forKey: "contents") == nil)
        return bytes
    }
    precondition(pixels(nil) != pixels(-2))
    precondition(pixels(80) == pixels(80, 15))
    precondition(pixels(99.9) == pixels(99.9, 15))
    precondition(pixels(130) == pixels(150))
    let a = pixels(100), b = pixels(100, 15)
    precondition(a != b)
    func alpha(_ x: Int, _ y: Int) -> UInt8 { a[(y * width + x) * 4 + 3] }
    for x in [4, 21] {
        for y in [4, 231] { precondition(alpha(x, y) == 0) }
    }
    precondition(alpha(13, 6) > 240 && alpha(13, 230) > 240)

    // A single view must survive repeated orientation changes at a constant reading.
    let gauge = GlowView(frame: rect)
    gauge.update(65)
    for horizontal in [true, false, true] {
        gauge.frame = CGRect(origin: .zero, size: horizontal ? CGSize(width: 228, height: 18) : rect.size)
        gauge.layoutSubtreeIfNeeded()
        let shell = gauge.layer!.sublayers!.first!
        let inner = shell.sublayers!.first!
        let fill = inner.sublayers!.first!
        precondition(shell.cornerRadius == 9 && inner.cornerRadius == inner.bounds.width / 2)
        precondition(shell.masksToBounds && inner.masksToBounds)
        let filled = fill.convert(fill.bounds, to: gauge.layer!)
        if horizontal {
            precondition(filled.minX < 2 && abs(filled.maxX - 114) < 0.01)
        } else {
            precondition(filled.minY < 2 && abs(filled.maxY - 114) < 0.01)
        }
    }
    gauge.update(99.99)
    gauge.update(100)
    gauge.frame = rect
    gauge.layoutSubtreeIfNeeded()
    let movingFill = gauge.layer!.sublayers![0].sublayers![0].sublayers![0]
    precondition(movingFill.backgroundColor == purple.cgColor)
    let transition = movingFill.animation(forKey: "backgroundColor") as! CAKeyframeAnimation
    precondition((transition.values?.count ?? 0) > 2)
    precondition(movingFill.animation(forKey: "bounds") != nil)
    // 转向后电弧应继续播放。取每列最低不透明度排除电弧和粒子，核对底层渐变。
    let loop = movingFill.sublayers![0].animation(forKey: "contents") as! CAKeyframeAnimation
    let frames = loop.values as! [CGImage]
    gauge.update(99.99)
    precondition(movingFill.backgroundColor == Palette.color(99.99).cgColor)
    precondition(movingFill.animation(forKey: "backgroundColor") != nil)
    precondition(movingFill.sublayers![0].animation(forKey: "contents") == nil)
    print("PASS 蓝绿橙不变，黄红紫连续渐变，100°C 电弧开关独立")
    precondition(frames.count == 90)
    for image in frames {
        let w = image.width, h = image.height
        let bytes = rgba(w, h) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        func minAlpha(_ x: Int) -> UInt8 { (0..<h).map { bytes[($0 * w + x) * 4 + 3] }.min()! }
        let center = minAlpha(w / 2)
        precondition(center > 0 && minAlpha(0) > center && minAlpha(w - 1) > center)
    }
    for y in 0..<height {
        for x in 0..<width {
            let offset = ((height - 1 - y) * width + x) * 4
            if !rect.contains(CGPoint(x: x, y: y)) { precondition(a[offset + 3] == 0) }
            if y >= 180 || x <= 4 || x >= 21 || y <= 4 {
                precondition(a[offset...offset + 3] == b[offset...offset + 3])
            }
        }
    }
}
