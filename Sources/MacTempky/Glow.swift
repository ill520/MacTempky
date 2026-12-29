import AppKit
import QuartzCore

@MainActor
enum Palette {
    // 图表、面板和动画共用连续色带，电弧单独按实测阈值开关。
    private static let stops: [(Double, Int)] = [
        (0, 0xffffff), (6, 0xb0eaff), (12, 0x74d6ff), (18, 0xa8fbdb),
        (20, 0xb2ffd1), (26, 0x93f8a6), (30, 0x65f590), (36, 0x32e97d),
        (38, 0x34e573), (44, 0x97de4c), (48, 0xe6d33f), (50, 0xffbc37),
        (60, 0xff8e32), (70, 0xff6031), (80, 0xff4025), (90, 0xff100f),
        (95, 0xf51986), (GlowMotion.threshold, 0xba38ff)
    ]

    static func gradient(from low: Double, to high: Double) -> CGGradient? {
        guard high > low else { return nil }
        let ticks = [low] + stops.map(\.0).filter { $0 > low && $0 < high } + [high]
        let locations = ticks.map { CGFloat(($0 - low) / (high - low)) }
        let colors = ticks.map { color($0).cgColor }
        return CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: colors as CFArray, locations: locations)
    }

    static func color(_ temperature: Double) -> NSColor {
        guard temperature.isFinite else { return .secondaryLabelColor }
        let t = min(GlowMotion.threshold, max(0, temperature))
        let i = stops.lastIndex { $0.0 < t } ?? 0
        let (low, a) = stops[i]
        let (high, b) = stops[i + 1]
        let fraction = (t - low) / (high - low)
        func channel(_ shift: Int) -> CGFloat {
            let start = Double((a >> shift) & 255)
            let end = Double((b >> shift) & 255)
            return (start + (end - start) * fraction) / 255
        }
        return NSColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
    }
}

/// 时间使用单调时钟。高温开关始终跟随新样本，动画只影响视觉读数。
struct GlowMotion {
    static let threshold = 100.0
    private(set) var start = 0.0
    private var target: Double?
    private var startPower = 0.0
    private var targetPower = 0.0
    private var began = 0.0
    private(set) var duration = 0.0

    var electric: Bool { (target ?? 0) >= Self.threshold }

    @discardableResult
    mutating func update(_ reading: Double?, at time: Double) -> Bool {
        guard let reading, reading.isFinite else {
            guard target != nil else { return false }
            self = GlowMotion()
            return true
        }
        let next = min(130, max(0, reading))
        if let target {
            if target == next { return false }
            // 只忽略相对上次目标的微小摆动。不可吞掉跨阈值、归零或满量程。
            if abs(next - target) < 0.12, electric == (next >= Self.threshold),
               min(target, next) > 0, max(target, next) < 130 { return false }
        }
        let power = next >= Self.threshold
            ? 0.45 + 0.55 * sqrt((next - Self.threshold) / (130 - Self.threshold)) : 0
        startPower = target == nil ? power : intensity(at: time)
        targetPower = power
        start = next == 0 ? 0 : (value(at: time) ?? next)
        target = next
        began = time
        duration = start == next && (power == 0 || startPower == power)
            ? 0 : (next > start ? 0.42 : 0.96)
        return true
    }

    private func progress(at time: Double) -> Double {
        guard duration > 0, time < began + duration else { return 1 }
        let t = max(0, min(1, (time - began) / duration))
        return t * t * (3 - 2 * t)
    }

    func value(at time: Double) -> Double? {
        guard let target else { return nil }
        let fraction = progress(at: time)
        return fraction == 1 ? target : start + (target - start) * fraction
    }

    func intensity(at time: Double) -> Double {
        guard electric else { return 0 }
        return startPower + (targetPower - startPower) * progress(at: time)
    }

    func needsFrames(at time: Double) -> Bool {
        electric || (duration > 0 && time < began + duration)
    }
}

@MainActor
final class GlowView: NSView {
    // Generate textures off the UI thread. Show the first frame immediately if still loading.
    private var loopReady = false
    private var preparing = false
    private var motion = GlowMotion()
    private var paused = false
    private let shell = CALayer()
    private let interior = CALayer()
    private let fill = CALayer()
    private let light = CALayer()
    private let glass = CAGradientLayer()
    private let bolt = CALayer()
    private let missing = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(shell)
        shell.masksToBounds = true
        shell.addSublayer(interior)
        interior.masksToBounds = true
        interior.backgroundColor = NSColor(srgbRed: 0.055, green: 0.075, blue: 0.13, alpha: 0.94).cgColor
        interior.addSublayer(fill)
        fill.anchorPoint = .zero
        fill.masksToBounds = true
        fill.addSublayer(bolt)
        interior.addSublayer(light)
        // A narrow specular reflection along the glass, kept inside the rim.
        glass.startPoint = CGPoint(x: 0, y: 0.5)
        glass.endPoint = CGPoint(x: 1, y: 0.5)
        glass.colors = [CGColor(gray: 1, alpha: 0.08), CGColor(gray: 1, alpha: 0.32),
                        CGColor(gray: 1, alpha: 0), CGColor(gray: 0, alpha: 0.14),
                        CGColor(gray: 1, alpha: 0.12)]
        glass.locations = [0, 0.14, 0.44, 0.85, 1]
        interior.addSublayer(glass)
        interior.addSublayer(missing)
        missing.strokeColor = CGColor(gray: 0.65, alpha: 1)
        missing.fillColor = nil
        refresh(animated: false)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(_ temperature: Double?) {
        if motion.update(temperature, at: CACurrentMediaTime()) { refresh(animated: true) }
    }

    func setPaused(_ paused: Bool) {
        self.paused = paused
        refresh(animated: false)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh(animated: false)
        guard window != nil, !loopReady, !preparing else { return }
        preparing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            _ = GlowView.frames
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.preparing = false
                self.loopReady = true
                if self.window != nil && self.motion.electric && !self.paused {
                    self.startLoop()
                }
            }
        }
    }

    override func layout() {
        super.layout()
        guard bounds.size != drawnSize else { return }
        if bounds.width == drawnSize.height && bounds.height == drawnSize.width {
            // Reorient the entire assembly without interrupting an in-flight temperature change.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            orientShell()
            CATransaction.commit()
        } else {
            refresh(animated: false)
        }
    }

    private var drawnSize = CGSize.zero

    private func orientShell() {
        drawnSize = bounds.size
        shell.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let horizontal = bounds.width > bounds.height
        shell.setAffineTransform(horizontal ? CGAffineTransform(rotationAngle: -.pi / 2) : .identity)
    }

    // 每次采样只提交终点，由合成器完成图层过渡。所有子层坐标从左下角算起。
    private func refresh(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let t = motion.value(at: .infinity)
        let value = t ?? 0
        let hot = motion.electric && !paused
        let power = motion.intensity(at: .infinity)
        let duration = animated && !paused ? motion.duration : 0
        // Keep the texture, fill and lightning in one coordinate system. A quarter turn
        // maps bottom-to-top to left-to-right without stretching the arc.
        let width = min(bounds.width, bounds.height)
        let height = max(bounds.width, bounds.height)
        let rim = min(width / 4, max(1 / (window?.backingScaleFactor ?? 2), width * 0.06))
        shell.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        orientShell()
        shell.cornerRadius = width / 2
        interior.frame = shell.bounds.insetBy(dx: rim, dy: rim)
        let box = interior.bounds
        interior.cornerRadius = box.width / 2
        glass.frame = box
        light.frame = box
        bolt.frame = box
        missing.frame = box
        missing.isHidden = t != nil
        if t == nil {
            let path = CGMutablePath()
            let r = box.width * 0.34
            for sign: CGFloat in [-1, 1] {
                path.move(to: CGPoint(x: box.midX - r, y: box.midY - sign * r))
                path.addLine(to: CGPoint(x: box.midX + r, y: box.midY + sign * r))
            }
            missing.lineWidth = rim
            missing.path = path
        }

        func transition(_ layer: CALayer, _ property: String, _ end: Any, snap: Bool = false) {
            let start = (layer.presentation() ?? layer).value(forKeyPath: property)
            layer.setValue(end, forKeyPath: property)
            layer.removeAnimation(forKey: property)
            guard let start, duration > 0, !snap else { return }
            let animation = CABasicAnimation(keyPath: property)
            animation.fromValue = start
            animation.toValue = end
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(animation, forKey: property)
        }
        let border: CGColor
        if t == nil {
            border = CGColor(gray: 0.55, alpha: 1)
        } else if value == 0 {
            border = CGColor(gray: 1, alpha: 1)
        } else {
            let level = hot ? min(1, 0.04 + 1.22 * power) : 0
            border = NSColor(srgbRed: 0.47 + 0.53 * level,
                             green: 0.54 + (0.35 * power * power - 0.40) * level,
                             blue: 0.64 + (0.45 * power - 0.09) * level, alpha: 1).cgColor
        }
        transition(shell, "backgroundColor", border, snap: !hot)
        var target = box
        target.size.height *= value / 130
        transition(fill, "bounds", NSValue(rect: target))
        let startColor = (fill.presentation() ?? fill).backgroundColor
        fill.backgroundColor = Palette.color(value).cgColor
        fill.removeAnimation(forKey: "backgroundColor")
        if duration > 0, let startColor {
            // 大跨度跳变也要经过完整色带，不能直接在两个端点之间混色。
            let color = CAKeyframeAnimation(keyPath: "backgroundColor")
            let start = motion.start
            color.values = [startColor] + (1...30).map {
                Palette.color(start + (value - start) * Double($0) / 30).cgColor
            }
            color.duration = duration
            color.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            fill.add(color, forKey: "backgroundColor")
        }
        if hot {
            light.contents = Self.halo
            if loopReady || window == nil { startLoop() }
            else { bolt.contents = Self.firstFrame }
        } else {
            bolt.removeAnimation(forKey: "contents")
        }
        let strength = hot ? 0.035 + 0.965 * power : 0
        transition(bolt, "opacity", strength, snap: !hot)
        transition(light, "opacity", strength, snap: !hot)
    }

    private func startLoop() {
        guard bolt.animation(forKey: "contents") == nil, !Self.frames.isEmpty else { return }
        let arc = CAKeyframeAnimation(keyPath: "contents")
        arc.values = Self.frames
        arc.duration = 1.5
        arc.calculationMode = .discrete
        arc.repeatCount = .infinity
        bolt.contents = Self.frames.first
        bolt.add(arc, forKey: "contents")
    }

    private nonisolated static func texture(_ draw: (CGContext, CGRect) -> Void) -> CGImage? {
        let box = CGRect(x: 0, y: 0, width: 14, height: 208)
        guard let c = CGContext(data: nil, width: 14, height: 208, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(c, box)
        return c.makeImage()
    }

    private static let halo = texture { c, box in
        c.setStrokeColor(NSColor(srgbRed: 1, green: 0.04, blue: 0.91, alpha: 1).cgColor)
        for i in 1...4 {
            let width = CGFloat(i)
            c.setLineWidth(width)
            c.setAlpha(0.46 / width)
            let rect = box.insetBy(dx: width / 2, dy: width / 2)
            c.addPath(CGPath(roundedRect: rect, cornerWidth: rect.width / 2,
                             cornerHeight: rect.width / 2, transform: nil))
            c.strokePath()
        }
    }

    // 首帧和后台预生成各自创建渐变。跨线程只共享缓存好的图像。
    private nonisolated static let firstFrame = makeFrame(0, groove: makeGroove())
    private nonisolated static let frames: [CGImage] = {
        let groove = makeGroove()
        return (0..<90).compactMap { makeFrame($0, groove: groove) }
    }()

    private nonisolated static func makeFrame(_ frame: Int, groove: CGGradient?) -> CGImage? {
        texture { c, box in
            if let groove {
                c.drawLinearGradient(groove, start: .zero, end: CGPoint(x: box.width, y: 0), options: [])
            }
            arc(in: box, progress: Double(frame) / 90, context: c)
        }
    }

    private nonisolated static func makeGroove() -> CGGradient? {
        let edge = NSColor(srgbRed: 1, green: 0, blue: 0.97, alpha: 0.67).cgColor
        let center = NSColor(srgbRed: 0.19, green: 0, blue: 0.60, alpha: 0.53).cgColor
        return CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [edge, center, edge] as CFArray, locations: [0, 0.5, 1])
    }

    private nonisolated static func arc(in fill: CGRect, progress: Double, context c: CGContext) {
        // 连续相位让折线游走，同一时刻重绘不会随机跳位。
        let phase = progress * 2 * .pi
        let w = fill.width
        let count = 96
        let path = CGMutablePath()
        for i in 0...count {
            let y = fill.height * Double(i) / Double(count)
            let p = y / w
            let drift = 0.18 * sin(2.6 * p - phase) + 0.09 * sin(6.9 * p + phase * 2)
            let jag = 0.074 * sin(23 * p - phase * 3) + 0.05 * sin(39 * p + phase)
            let point = CGPoint(x: fill.midX + w * (drift + jag), y: fill.minY + y)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        c.setLineJoin(.round)
        func stroke(_ width: CGFloat, _ color: CGColor) {
            c.addPath(path)
            c.setStrokeColor(color)
            c.setLineWidth(width)
            c.strokePath()
        }
        stroke(w * 0.37, NSColor(srgbRed: 0.46, green: 0, blue: 1, alpha: 0.64).cgColor)
        stroke(w * 0.22, NSColor(srgbRed: 1, green: 0.25, blue: 1, alpha: 0.75).cgColor)
        stroke(w * 0.09, CGColor(gray: 1, alpha: 1))
        for i in 0..<12 {
            let k = Double(i)
            let age = (progress + k * 0.618).truncatingRemainder(dividingBy: 1)
            let glow = sin(.pi * age)
            let x = fill.midX + w * 0.38 * sin(13.8 * k + age)
            let y = fill.minY + fill.height * (k + age) / 12
            let size = 1.0
            c.setFillColor(CGColor(gray: 1, alpha: glow))
            c.fill(CGRect(x: x - size / 2, y: y, width: size, height: size * 1.5))
        }
    }
}
