import AppKit

@MainActor
func runHistoryTests() throws {
    precondition(TemperatureHistory.localFile == nil)
    precondition(PanelLayout.cardSize == CGSize(width: 262, height: 222))
    var series = TemperatureSeries()
    let now = 1_800_000_000.0
    let start = now - TemperatureSeries.day
    for i in 0...86400 {
        let temp: Double = i == 0 ? 150 : i == 37 ? 119.5 : i == 38 ? 23.4 : 45
        _ = series.record(i == 60 ? nil : temp, at: start + Double(i))
    }
    let plot = TemperaturePlot(points: series.points, now: now)
    precondition(plot.span == TemperatureSeries.day && series.points.count == 86399)
    precondition(plot.runs.count == 2 && plot.runs[0].last?.time == start + 59)
    precondition(plot.runs[1].first?.time == start + 61 && plot.runs[1].last?.time == now)
    let points = plot.runs.flatMap { $0 }
    precondition(points.count < 150)
    precondition(plot.high?.degrees == 119.5 && plot.low?.degrees == 23.4)
    precondition(points.contains(plot.high!) && points.contains(plot.low!))
    precondition(zip(points, points.dropFirst()).allSatisfy { $0.time < $1.time })
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("History/temperatures.sqlite")
    do {
        let database = try HistoryDatabase(file: file)
        try database.save(Array(series.points), at: now)
    }
    do {
        let database = try HistoryDatabase(file: file)
        let restored = try database.load(at: now)
        precondition(restored.count == series.points.count)
        let oldPlot = TemperaturePlot(points: restored[...], now: now)
        precondition(oldPlot.high == plot.high && oldPlot.low == plot.low && oldPlot.runs == plot.runs)
        let pruned = try database.load(at: now + 38)
        precondition(pruned.first?.time == start + 39)
        let expired = try database.load(at: now + TemperatureSeries.day)
        precondition(expired.isEmpty)
        let rollback = try database.load(at: now)
        precondition(rollback.isEmpty)
    }
    series.trim(at: now + TemperatureSeries.day)
    precondition(series.points.isEmpty)
    let empty = TemperaturePlot(points: series.points, now: now)
    precondition(empty.runs.isEmpty && empty.high == nil && empty.low == nil)
    for temp in [Double.nan, .infinity, 0, -1, 161] {
        precondition(series.record(temp, at: now) == nil)
    }
    _ = series.record(40, at: now)
    _ = series.record(40, at: now + 1)
    _ = series.record(40, at: now + 8)
    let flat = TemperaturePlot(points: series.points, now: now + 8)
    precondition(flat.runs.count == 2 && flat.high?.degrees == flat.low?.degrees)
    precondition(flat.span == 60)
    series.trim(at: now + 1)
    precondition(series.points.last?.time == now + 1)
    precondition(series.record(42, at: now + 2)?.startsRun == true)

    func snapshot(_ store: TemperatureHistory, at time: Double) -> TemperaturePlot {
        var result: TemperaturePlot?
        store.snapshot(at: time) { result = $0 }
        let deadline = Date(timeIntervalSinceNow: 4)
        while result == nil && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        return result!
    }
    do {
        let store = TemperatureHistory(file: file, now: now)
        store.record(52.8, at: now)
        store.record(70, at: now + 1)
        store.flush(at: now + 1)
    }
    let afterExit = TemperatureHistory(file: file, now: now + 2)
    afterExit.record(64.1, at: now + 2)
    let recovered = snapshot(afterExit, at: now + 2)
    precondition(!recovered.storageFailed && recovered.runs.count == 2)
    precondition(recovered.high?.degrees == 70 && recovered.low?.degrees == 52.8)
    afterExit.record(83, at: now + 33)
    // Wait behind the queued automatic save without forcing an explicit flush.
    let saved = snapshot(afterExit, at: now + 33)
    precondition(!saved.storageFailed && saved.high?.degrees == 83)
    let persisted = try HistoryDatabase(file: file).load(at: now + 33)
    precondition(persisted.last?.degrees == 83)
    let blocked = TemperatureHistory(file: file.appendingPathComponent("invalid"), now: now)
    blocked.record(42, at: now)
    let fallback = snapshot(blocked, at: now)
    precondition(fallback.storageFailed && fallback.high?.degrees == 42)
    let sleepFile = directory.appendingPathComponent("sleep.sqlite")
    let sleep = TemperatureHistory(file: sleepFile, now: now)
    sleep.record(60, battery: 34, at: now)
    sleep.record(62, battery: 65, at: now + 1)
    sleep.record(nil, at: now + 2)
    sleep.didWake(at: now + 14400)
    sleep.record(43, battery: 32, at: now + 14400)
    sleep.flush(at: now + 14400)
    let filled = snapshot(sleep, at: now + 14400)
    precondition(filled.bridges.count == 1 && filled.low?.degrees == 43 && filled.high?.degrees == 62)
    let bridge = filled.bridges[0]
    precondition(bridge.first == filled.runs.first?.last && bridge.last == filled.runs.last?.first)
    let middle = filled.cursor(at: now + 7200, tolerance: 0)
    precondition(middle.estimated && abs(middle.point!.degrees - 31.5) < 0.1)
    precondition(filled.cursor(at: now + 1.1, tolerance: 0.2).point == filled.high)
    let stored = try HistoryDatabase(file: sleepFile).load(at: now + 14400)
    precondition(stored.count == 3 && stored.last!.followsSleep)
    let cold = TemperaturePlot(points: stored[...], now: now + 14400)
    let interpolated = cold.cursor(at: now + 7200, tolerance: 0)
    precondition(interpolated.estimated && (43...62).contains(interpolated.point!.degrees))
    precondition(TemperaturePlot(points: stored[...], now: now + 14400, batteryMedian: 33).bridges.count == 1)
    let unknown = TemperaturePlot(points: series.points, now: now + 2, batteryMedian: 33)
    precondition(unknown.cursor(at: now + 1.5, tolerance: 0).estimated)
    sleep.record(nil, at: now + 14401)
    sleep.record(90, at: now + 14700)
    let missing = snapshot(sleep, at: now + 14700)
    precondition(missing.cursor(at: now + 14500, tolerance: 0).estimated)
    let expired = snapshot(sleep, at: now + 86402)
    precondition(expired.runs.first?.first?.time == now + 14400)
    precondition(expired.bridges.allSatisfy { $0.first!.time >= now + 2 })
    let batteryOnly = TemperatureHistory(file: nil, now: now)
    batteryOnly.record(nil, battery: 26, at: now)
    batteryOnly.record(nil, battery: 28, at: now + 60)
    let only = snapshot(batteryOnly, at: now + 60)
    precondition(only.low == nil && only.high == nil && only.runs.isEmpty)
    precondition(only.cursor(at: now + 30, tolerance: 0).point?.degrees == 27)
    precondition(snapshot(batteryOnly, at: now + 86461).bridges.isEmpty)
    let delayed = TemperatureHistory(file: nil, now: now)
    delayed.record(85, battery: 30, at: now)
    delayed.record(nil, battery: 24, at: now + 15000)
    delayed.didWake(at: now + 36000)
    delayed.record(65, battery: 34, at: now + 36030)
    let late = snapshot(delayed, at: now + 36030)
    precondition(!late.runs.last!.first!.followsSleep)
    let during = late.cursor(at: now + 15000, tolerance: 0)
    precondition(during.estimated && abs(during.point!.degrees - 24) < 0.1)
    checkGapRendering(now: now)
    print("PASS 休眠、普通缺测、延迟唤醒、重启、纯电池、过期清理和连续曲线像素")
    checkChartPalette()
    let graph = CGRect(x: 35, y: 26, width: 198, height: 51)
    precondition(TemperatureChart.y(for: -10, in: graph) == graph.maxY)
    precondition(TemperatureChart.y(for: 60, in: graph) == graph.midY)
    precondition(TemperatureChart.y(for: 130, in: graph) == graph.minY)
    precondition(TemperatureChart.y(for: -20, in: graph) == graph.maxY)
    for extremes in [(59.9, 60.1), (5.0, 160.0), (60.0, 60.0)] {
        var samples = TemperatureSeries()
        _ = samples.record(extremes.0, at: now - 2)
        _ = samples.record(60, at: now - 1)
        _ = samples.record(extremes.1, at: now)
        let chart = TemperaturePlot(points: samples.points, now: now)
        precondition(chart.high?.degrees == extremes.1 && chart.low?.degrees == extremes.0)
        precondition(TemperatureChart.y(for: chart.runs[0][1].degrees, in: graph) == graph.midY)
        if extremes.1 > 130 {
            precondition(TemperatureChart.y(for: chart.high!.degrees, in: graph) == graph.minY)
        }
    }
    print("PASS 固定纵轴 −10°C、60°C、130°C，超范围保留原始极值")
    print("PASS 24 小时滚动、极值、断点、重启恢复、存储失败和温标")
}

@MainActor
private func checkGapRendering(now: Double) {
    // A long ordinary break, a narrow measured hot interval, sleep, a short retry and both edges.
    let origin = now - TemperatureSeries.day
    var series = TemperatureSeries()
    for (a, b, degrees) in [(60, 13800, 75.0), (51000, 52020, 112.0),
                            (66000, 72000, 45.0), (72003, 83400, 86.0)] {
        for second in a...b {
            if second == 72003 { _ = series.record(nil, at: origin + 72002) }
            _ = series.record(degrees, at: origin + Double(second), afterSleep: second == 66000)
        }
    }
    let plot = TemperaturePlot(points: series.points, now: now, batteryMedian: 26)
    precondition(plot.runs.count == 4 && plot.bridges.count == 5)
    precondition(plot.bridges.filter { $0.last?.followsSleep == true }.count == 1)
    precondition(plot.low?.degrees == 45 && plot.high?.degrees == 112)
    precondition(abs(plot.cursor(at: origin + 32400, tolerance: 0).point!.degrees - 26) < 0.1)
    let hot = plot.cursor(at: origin + 51500, tolerance: 0)
    precondition(hot.point?.degrees == 112 && !hot.estimated)
    precondition(plot.cursor(at: origin + 72001, tolerance: 0).estimated)
    let noBattery = TemperaturePlot(points: series.points, now: now, batteryMedian: .nan)
    precondition(noBattery.cursor(at: origin, tolerance: 0).estimated && noBattery.cursor(at: now, tolerance: 0).estimated)
    precondition(noBattery.cursor(at: origin + 32400, tolerance: 0).estimated)
    let empty = TemperaturePlot(points: [], now: now, batteryMedian: .infinity)
    precondition(empty.bridges.isEmpty && empty.cursor(at: now, tolerance: 0).point == nil)
    for i in 0...396 {
        let value = plot.cursor(at: origin + 86400 * Double(i) / 396, tolerance: 0)
        precondition(value.point?.degrees.isFinite == true)
        precondition(noBattery.cursor(at: origin + 86400 * Double(i) / 396, tolerance: 0).point?.degrees.isFinite == true)
    }
    let view = TemperatureChart(frame: CGRect(x: 0, y: 0, width: 238, height: 97))
    view.present(plot)
    let width = 476, height = 194
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 2, y: -2)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    view.draw(view.bounds)
    NSGraphicsContext.restoreGraphicsState()
    let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
    for x in 70..<466 {
        // The translucent fill and grid alone cannot satisfy this check.
        precondition((52...154).contains { y in pixels[(y * width + x) * 4 + 3] > 185 },
                     "温度曲线有空白列 \(x)")
    }
}

@MainActor
private func checkChartPalette() {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    // Use a tenth of a degree per pixel to limit rasterization error near steep stops.
    let context = CGContext(data: nil, width: 1410, height: 1, bitsPerComponent: 8,
                            bytesPerRow: 0, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let gradient = Palette.gradient(from: TemperatureChart.scale.lowerBound, to: TemperatureChart.scale.upperBound)!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0.5, y: 0),
                               end: CGPoint(x: 1400.5, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
    for index in Array(stride(from: 0, through: 1400, by: 10)) + [1099, 1101] {
        let color = Palette.color(Double(index) / 10 - 10)
        for (i, channel) in [color.redComponent, color.greenComponent, color.blueComponent].enumerated() {
            precondition(abs(Double(pixels[index * 4 + i]) - channel * 255) < 3, "温标像素不一致，位置 \(index)")
        }
    }
}
