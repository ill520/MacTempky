import AppKit

struct TemperaturePlot: Sendable {
    let now: TimeInterval
    let span: TimeInterval
    let low: TemperaturePoint?
    let high: TemperaturePoint?
    let storageFailed: Bool
    let runs: [[TemperaturePoint]]
    let bridges: [[TemperaturePoint]]

    init(points: ArraySlice<TemperaturePoint>, now: TimeInterval, storageFailed: Bool = false,
         batteryMedian: Double? = nil, batterySamples: [(time: TimeInterval, value: Double)] = []) {
        self.now = now
        self.storageFailed = storageFailed
        let age = now - min(points.first?.time ?? now, batterySamples.first?.time ?? now)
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
        // Only the rendering layer sees estimates. The database and extrema still use raw samples.
        let reference = batteryMedian.flatMap { Sensor.batteryRange.contains($0) ? $0 : nil }
        var estimates: [[TemperaturePoint]] = []
        var batteryIndex = 0
        func fill(_ left: TemperaturePoint?, _ right: TemperaturePoint?) {
            let start = left?.time ?? (now - span)
            let end = right?.time ?? now
            let duration = end - start
            guard duration > 0 else { return }
            // Scan the minute samples once, in time order. A real battery reading in this
            // interval takes precedence over the rolling reference.
            while batteryIndex < batterySamples.count &&
                    (batterySamples[batteryIndex].time < start || (left != nil && batterySamples[batteryIndex].time == start)) {
                batteryIndex += 1
            }
            let first = batteryIndex
            while batteryIndex < batterySamples.count &&
                    (batterySamples[batteryIndex].time < end || (right == nil && batterySamples[batteryIndex].time == end)) {
                batteryIndex += 1
            }
            let local = batterySamples[first..<batteryIndex].filter { Sensor.batteryRange.contains($0.value) }
            let sleeping = right?.followsSleep == true
            let baseline = reference.map { sleeping ? max(0, $0 - 1.5) : $0 }
            // No battery at startup or on a desktop Mac. Between two samples interpolate;
            // at an open edge extend only the nearest value, always marked as estimated.
            guard let fallback = baseline ?? local.first?.value else {
                guard let value = left?.degrees ?? right?.degrees else { return }
                let a = left ?? TemperaturePoint(time: start, degrees: value, startsRun: false)
                let b = right ?? TemperaturePoint(time: end, degrees: value, startsRun: false)
                estimates.append([a, b])
                return
            }
            let steps = max(2, Int(ceil(duration / 60)))
            var line: [TemperaturePoint] = []
            var index = 0
            for step in 0...steps {
                if step == 0, let left { line.append(left); continue }
                if step == steps, let right { line.append(right); continue }
                let f = Double(step) / Double(steps)
                let time = step == steps ? end : start + duration * f
                while index + 1 < local.count && local[index + 1].time <= time { index += 1 }
                let target: Double
                if !local.isEmpty {
                    let a = local[index], b = local[min(index + 1, local.count - 1)]
                    let fraction = b.time > a.time ? max(0, (time - a.time) / (b.time - a.time)) : 0
                    target = a.value + (b.value - a.value) * fraction
                } else { target = fallback }
                // Ramp from/to real endpoints. Brief retries should not produce deep spikes.
                let cool = exp(-(time - start) / 960) * (right == nil ? 1 : 1 - f)
                let wake = exp(-(end - time) / 240) * (left == nil ? 1 : f)
                let value = target + ((left?.degrees ?? target) - target) * cool
                    + ((right?.degrees ?? target) - target) * wake
                line.append(TemperaturePoint(time: time, degrees: value, startsRun: false))
            }
            estimates.append(line)
        }
        var previous: TemperaturePoint?
        for run in result {
            fill(previous, run.first)
            previous = run.last
        }
        fill(previous, nil)
        bridges = estimates
    }

    // Read the visible curve, including the same cubic easing used by the renderer.
    func cursor(at time: TimeInterval, tolerance: TimeInterval) -> (point: TemperaturePoint?, estimated: Bool) {
        if let peak = [high, low].compactMap({ $0 }).min(by: { abs($0.time - time) < abs($1.time - time) }),
           abs(peak.time - time) <= tolerance { return (peak, false) }
        for (segments, estimated) in [(runs, false), (bridges, true)] {
            for run in segments {
                guard let first = run.first, let last = run.last, time >= first.time, time <= last.time else { continue }
                if time == first.time { return (first, estimated) }
                guard let i = run.firstIndex(where: { $0.time >= time }) else { continue }
                let a = run[i - 1], b = run[i]
                let t = (time - a.time) / (b.time - a.time)
                let y = a.degrees + (b.degrees - a.degrees) * t * t * (3 - 2 * t)
                return (TemperaturePoint(time: time, degrees: y, startsRun: false), estimated)
            }
        }
        return (nil, false)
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
    private(set) var cursorX: CGFloat? { didSet { needsDisplay = true } }
    private var graph: CGRect { CGRect(x: 35, y: 26, width: bounds.width - 40, height: bounds.height - 46) }
    private static let clocks = ["HH:mm", "HH:mm:ss"].map { format in
        let formatter = DateFormatter()
        formatter.dateFormat = format
        return formatter
    }

    func clearCursor() { if cursorX != nil { cursorX = nil } }
    func track(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard bounds.contains(p), p.y >= graph.minY - 5, p.x >= graph.minX - 3 else {
            clearCursor()
            return
        }
        let x = min(graph.maxX, max(graph.minX, p.x))
        if cursorX != x { cursorX = x }
    }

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
        } else { description += data.bridges.isEmpty ? "\n等待有效读数" : "\n仅有电池估算" }
        if data.storageFailed { description += "\n本机存储不可用，暂时仅在内存中保留" }
        if !data.bridges.isEmpty { description += "\n≈ 表示缺测估算，不计入最高和最低温度。月牙表示已确认的休眠。" }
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
        let graph = self.graph
        var cursor: (x: CGFloat, y: CGFloat?, stamp: String, value: String, color: NSColor)?
        if let cursorX, let plot, plot.high != nil || !plot.bridges.isEmpty, graph.width > 0 {
            let unit = plot.span / graph.width
            let time = plot.now - (graph.maxX - cursorX) * unit
            let (point, estimated) = plot.cursor(at: time, tolerance: unit * 1.5)
            let stampTime = point?.time ?? time
            let clock = Self.clocks[plot.span <= 1800 ? 1 : 0]
            let stamp = clock.string(from: Date(timeIntervalSince1970: stampTime))
            let value = point.map { (estimated ? "≈" : "") + String(format: "%.1f°", $0.degrees) } ?? "缺测"
            cursor = (graph.maxX - (plot.now - stampTime) / unit, point.map { Self.y(for: $0.degrees, in: graph) },
                      stamp, value, point.map { Palette.color($0.degrees) } ?? muted)
        }
        text("近 24 小时", at: 1, y: 1, size: 11.5, weight: .semibold)
        if plot?.storageFailed == true {
            text("未存盘", at: 62, y: 2, size: 9, color: .systemOrange)
        }
        let ticks = [Self.scale.upperBound, 60, Self.scale.lowerBound]
        for tick in ticks {
            let y = Self.y(for: tick, in: graph)
            if let cursor, abs((cursor.y ?? graph.maxY) - y) < 11 { continue }
            let label = String(Int(tick)).replacingOccurrences(of: "-", with: "−") + "°C"
            text(label, at: graph.minX - 7, y: y - 6, size: 9, align: 1, color: muted)
        }
        guard let plot, plot.high != nil || !plot.bridges.isEmpty else {
            text("等待有效温度", at: graph.midX, y: graph.midY - 7, size: 11, align: 0.5, color: muted)
            return
        }
        if let high = plot.high, let low = plot.low {
            for (symbol, point, x) in [("↑", high, bounds.maxX - 64), ("↓", low, bounds.maxX - 1)] {
                text(symbol + String(format: " %.1f°", point.degrees), at: x, y: 1, size: 11.5,
                     align: 1, color: Palette.color(point.degrees), weight: .semibold)
            }
        } else {
            text("≈ 电池估算", at: bounds.maxX - 1, y: 2, size: 10, align: 1, color: muted)
        }

        func age(_ seconds: Double) -> String {
            if seconds >= 3600 { return String(Int(seconds / 3600)) + " 小时前" }
            if seconds >= 60 && seconds.truncatingRemainder(dividingBy: 60) == 0 {
                return String(Int(seconds / 60)) + " 分钟前"
            }
            if seconds >= 60 { return String(format: "%.1f 分钟前", seconds / 60) }
            return String(Int(seconds)) + " 秒前"
        }
        if let cursor {
            let inset: CGFloat = cursor.stamp.count > 5 ? 20 : 13
            text(cursor.stamp, at: min(bounds.maxX - inset, max(graph.minX, cursor.x)),
                 y: bounds.height - 13, size: 8.5, align: 0.5, weight: .semibold)
            text(cursor.value, at: graph.minX - 3, y: (cursor.y ?? graph.maxY) - 5,
                 size: 8, align: 1, color: cursor.color, weight: .semibold)
        } else {
            for (label, anchor) in [(age(plot.span), 0.0), (age(plot.span / 2), 0.5), ("现在", 1.0)] {
                text(label, at: graph.minX + graph.width * anchor, y: bounds.height - 13, size: 9.5,
                     align: anchor, color: muted, weight: .regular)
            }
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
        for run in plot.runs + plot.bridges {
            guard let first = run.first else { continue }
            if run.count == 1 { dot(first, radius: 1.5, outlined: false); continue }
            let part = CGMutablePath()
            var prior = position(first)
            part.move(to: prior)
            for point in run.dropFirst() {
                let next = position(point)
                let third = (next.x - prior.x) / 3
                part.addCurve(to: next, control1: CGPoint(x: prior.x + third, y: prior.y),
                              control2: CGPoint(x: next.x - third, y: next.y))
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
        if let high = plot.high, let low = plot.low {
            dot(high, radius: 3, outlined: true)
            if low.degrees != high.degrees { dot(low, radius: 3, outlined: true) }
        }
        for bridge in plot.bridges where bridge.last?.followsSleep == true {
            let a = position(bridge[0]), b = position(bridge[bridge.count - 1])
            guard b.x - a.x >= 10 else { continue }
            let mid = position(bridge[bridge.count / 2])
            text("☾", at: (a.x + b.x) / 2, y: min(mid.y + 2, graph.maxY - 8), size: 8,
                 align: 0.5, color: NSColor(srgbRed: 0.60, green: 0.87, blue: 0.78, alpha: 1))
        }
        if let cursor {
            ctx.saveGState()
            ctx.setLineWidth(0.55)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.55))
            ctx.move(to: CGPoint(x: cursor.x, y: graph.minY))
            ctx.addLine(to: CGPoint(x: cursor.x, y: graph.maxY))
            ctx.strokePath()
            if let y = cursor.y {
                ctx.setLineDash(phase: 0, lengths: [2, 2])
                ctx.move(to: CGPoint(x: graph.minX, y: y))
                ctx.addLine(to: CGPoint(x: cursor.x, y: y))
                ctx.strokePath()
                let rect = CGRect(x: cursor.x - 2, y: y - 2, width: 4, height: 4)
                ctx.setFillColor(cursor.color.cgColor)
                ctx.fillEllipse(in: rect)
                ctx.setLineDash(phase: 0, lengths: [])
                ctx.setStrokeColor(NSColor.white.cgColor)
                ctx.strokeEllipse(in: rect)
            }
            ctx.restoreGState()
        }
    }
}
