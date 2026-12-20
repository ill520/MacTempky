import AppKit

struct TemperaturePlot: Sendable {
    let now: TimeInterval
    let span: TimeInterval
    let low: TemperaturePoint?
    let high: TemperaturePoint?
    let storageFailed: Bool
    let runs: [[TemperaturePoint]]

    init(points: ArraySlice<TemperaturePoint>, now: TimeInterval, storageFailed: Bool = false) {
        self.now = now
        self.storageFailed = storageFailed
        let age = now - (points.first?.time ?? now)
        let span = [60.0, 300, 900, 1800, 3600, 7200, 14400, 28800, 43200, 86400]
            .first { $0 >= age } ?? TemperatureSeries.day
        self.span = span
        let low = points.min { $0.degrees < $1.degrees }
        let high = points.max { $0.degrees < $1.degrees }
        self.low = low
        self.high = high
        // Reduce dense samples to the width of the chart. Preserve exact extrema,
        // endpoints and discontinuities even when several share a single column.
        var result: [[TemperaturePoint]] = []
        var run: [TemperaturePoint] = []
        var column = -1
        var sum = 0.0, time = 0.0
        var count = 0
        func flush() {
            if count > 0 {
                run.append(TemperaturePoint(time: time / Double(count), degrees: sum / Double(count),
                                            startsRun: run.isEmpty))
                count = 0
                sum = 0
                time = 0
            }
        }
        for index in points.indices {
            let p = points[index]
            let x = Int((p.time - now + span) * 116 / span)
            if p.startsRun || column != x { flush() }
            if p.startsRun && !run.isEmpty {
                result.append(run)
                run = []
            }
            column = x
            if run.isEmpty || p.time == low?.time || p.time == high?.time ||
                index + 1 == points.endIndex || points[index + 1].startsRun {
                flush()
                run.append(p)
            } else {
                sum += p.degrees
                time += p.time
                count += 1
            }
        }
        flush()
        if !run.isEmpty { result.append(run) }
        runs = result
    }
}

final class TemperatureChart: NSView {
    static let scale = -10.0...130.0

    // Clamp only the plotted position. Peak labels and saved readings retain their actual values.
    static func y(for degrees: Double, in graph: CGRect) -> CGFloat {
        let value = min(scale.upperBound, max(scale.lowerBound, degrees))
        let fraction = (value - scale.lowerBound) / (scale.upperBound - scale.lowerBound)
        return graph.maxY - graph.height * fraction
    }

    private(set) var plot: TemperaturePlot?
    override var isFlipped: Bool { true }

    func present(_ data: TemperaturePlot) {
        plot = data
        var description = "近 24 小时内的侧边条温度，纵轴固定为 −10°C 至 130°C"
        if let low = data.low, let high = data.high {
            func summary(_ point: TemperaturePoint) -> String {
                let date = Date(timeIntervalSince1970: point.time)
                let stamp = DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .medium)
                return stamp + String(format: "  %.1f°C", point.degrees)
            }
            description += "\n最高 " + summary(high) + "\n最低 " + summary(low)
        } else { description += "\n等待有效读数" }
        if data.storageFailed { description += "\n本机存储不可用，暂时仅在内存中保留" }
        toolTip = description
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(description)
        needsDisplay = true
    }

    private func text(_ string: String, at x: CGFloat, y: CGFloat, size: CGFloat,
                      align: CGFloat = 0, color: NSColor = .white, weight: NSFont.Weight = .medium) {
        let label = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: color
        ])
        label.draw(at: CGPoint(x: x - label.size().width * align, y: y))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let muted = NSColor(srgbRed: 0.66, green: 0.72, blue: 0.82, alpha: 1)
        let graph = CGRect(x: 35, y: 26, width: bounds.width - 40, height: bounds.height - 46)
        text("近 24 小时", at: 1, y: 1, size: 11.5, weight: .semibold)
        if plot?.storageFailed == true {
            text("未存盘", at: 62, y: 2, size: 9, color: .systemOrange)
        }
        let ticks = [Self.scale.upperBound, 60, Self.scale.lowerBound]
        for tick in ticks {
            let y = Self.y(for: tick, in: graph)
            let label = String(Int(tick)).replacingOccurrences(of: "-", with: "−") + "°C"
            text(label, at: graph.minX - 7, y: y - 6, size: 9, align: 1, color: muted)
        }
        guard let plot, let high = plot.high, let low = plot.low else {
            text("等待有效温度", at: graph.midX, y: graph.midY - 7, size: 11, align: 0.5, color: muted)
            return
        }
        for (symbol, point, x) in [("↑", high, bounds.maxX - 64), ("↓", low, bounds.maxX - 1)] {
            text(symbol + String(format: " %.1f°", point.degrees), at: x, y: 1, size: 11.5,
                 align: 1, color: Palette.color(point.degrees), weight: .semibold)
        }

        func age(_ seconds: Double) -> String {
            if seconds >= 3600 { return String(Int(seconds / 3600)) + " 小时前" }
            if seconds >= 60 && seconds.truncatingRemainder(dividingBy: 60) == 0 {
                return String(Int(seconds / 60)) + " 分钟前"
            }
            if seconds >= 60 { return String(format: "%.1f 分钟前", seconds / 60) }
            return String(Int(seconds)) + " 秒前"
        }
        for (label, anchor) in [(age(plot.span), 0.0), (age(plot.span / 2), 0.5), ("现在", 1.0)] {
            text(label, at: graph.minX + graph.width * anchor, y: bounds.height - 13, size: 9.5,
                 align: anchor, color: muted, weight: .regular)
        }
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.15))
        ctx.setLineWidth(0.6)
        ctx.setLineDash(phase: 0, lengths: [2, 3])
        for tick in ticks {
            let y = Self.y(for: tick, in: graph)
            ctx.move(to: CGPoint(x: graph.minX, y: y))
            ctx.addLine(to: CGPoint(x: graph.maxX, y: y))
        }
        ctx.strokePath()
        ctx.restoreGState()
        func position(_ p: TemperaturePoint) -> CGPoint {
            CGPoint(x: graph.maxX - graph.width * (plot.now - p.time) / plot.span,
                    y: Self.y(for: p.degrees, in: graph))
        }
        guard let ramp = Palette.gradient(from: Self.scale.lowerBound, to: Self.scale.upperBound) else { return }
        func paint(_ path: CGPath, alpha: CGFloat) {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.setAlpha(alpha)
            ctx.drawLinearGradient(ramp, start: CGPoint(x: 0, y: graph.maxY),
                                   end: CGPoint(x: 0, y: graph.minY),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
        }
        func dot(_ p: TemperaturePoint, radius: CGFloat, outlined: Bool) {
            let pt = position(p)
            let rect = CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)
            ctx.setFillColor(Palette.color(p.degrees).cgColor)
            ctx.fillEllipse(in: rect)
            if outlined {
                ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
                ctx.setLineWidth(1)
                ctx.strokeEllipse(in: rect)
            }
        }
        let line = CGMutablePath(), shade = CGMutablePath()
        for run in plot.runs {
            guard let first = run.first else { continue }
            if run.count == 1 { dot(first, radius: 1.5, outlined: false); continue }
            let part = CGMutablePath()
            var prior = position(first)
            part.move(to: prior)
            for point in run.dropFirst() {
                let next = position(point)
                let mid = (prior.x + next.x) / 2
                part.addCurve(to: next, control1: CGPoint(x: mid, y: prior.y),
                              control2: CGPoint(x: mid, y: next.y))
                prior = next
            }
            line.addPath(part)
            part.addLine(to: CGPoint(x: prior.x, y: graph.maxY))
            part.addLine(to: CGPoint(x: position(first).x, y: graph.maxY))
            part.closeSubpath()
            shade.addPath(part)
        }
        paint(shade, alpha: 0.12)
        paint(line.copy(strokingWithWidth: 1.8, lineCap: .round, lineJoin: .round, miterLimit: 1), alpha: 1)
        dot(high, radius: 3, outlined: true)
        if low.degrees != high.degrees { dot(low, radius: 3, outlined: true) }
    }
}
