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
    for t in -10...130 {
        let color = Palette.color(Double(t))
        for (i, channel) in [color.redComponent, color.greenComponent, color.blueComponent].enumerated() {
            precondition(abs(Double(pixels[(t + 10) * 10 * 4 + i]) - channel * 255) < 3)
        }
    }
}
