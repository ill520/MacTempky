import AppKit

func runDiagnosticTests() throws {
    let unknown = Hardware(model: "not-a-model", chip: "not-a-chip")
    let raw = try Diagnostic(unknown, state: .unsupported).data()
    precondition(!String(decoding: raw, as: UTF8.self).contains("not-a-"))
    let device = Hardware(model: "Mac15,13", chip: "Apple M3")
    let keys = ["Tp1A", "Tg02", "TB0T"]
    let report = Diagnostic(device, state: .ready, inventory: keys, active: Channels.candidates(keys))
    precondition(report.status.contains("实验"))
    for state in [Diagnostic.State.timeout, .validationTimeout, .partial] {
        let diagnostic = Diagnostic(device, state: state, inventory: keys, active: Channels.candidates(keys))
        let data = try diagnostic.data()
        let restored = try JSONDecoder().decode(Diagnostic.self, from: data)
        precondition(restored == diagnostic && !restored.status.isEmpty)
        precondition(!String(decoding: data, as: UTF8.self).contains("cpuAverage"))
    }
    // A large inventory spans multiple pipe reads. The sender stays open after replying.
    let manyKeys = (0..<640).map { String(format: "T%03X", $0) }
    var reply = Reading.missing
    reply.diagnostic = Diagnostic(device, state: .checking, inventory: manyKeys)
    let pipe = Pipe()
    var bytes = try JSONEncoder().encode(reply)
    bytes.append(10)
    precondition(bytes.count > 4096)
    try pipe.fileHandleForWriting.write(contentsOf: bytes)
    precondition(SensorService.receive(from: pipe.fileHandleForReading) == reply)
    try pipe.fileHandleForWriting.close()
    precondition(SensorService.receive(from: pipe.fileHandleForReading) == nil)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("example.json")
    try report.write(to: file)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    precondition(Set(json.keys) == ["schema", "model", "chip", "support", "state", "macOS",
                                   "version", "temperatureKeys", "accepted"])
    precondition(json["temperatureKeys"] as? [String] == keys)
    precondition(json["support"] as? String == "experimental")
    do {
        try report.write(to: folder.appendingPathComponent("bad.txt"))
        preconditionFailure("非 JSON 路径未被拒绝")
    } catch CocoaError.fileWriteInvalidFileName {}
}

@MainActor
func runSaveDialogTest() {
    let panel = PanelController()
    var sample = Reading.missing
    sample.diagnostic = Diagnostic(.current, state: .unavailable)
    panel.update(sample)
    let menu = panel.contextMenu()
    precondition(menu.items.first?.title.contains("读取失败") == true)
    let item = menu.item(withTitle: "导出兼容性报告…")!
    precondition(NSApp.sendAction(item.action!, to: item.target, from: item))
    let until = Date(timeIntervalSinceNow: 5)
    while Date() < until {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        if let dialog = NSApp.windows.compactMap({ $0 as? NSSavePanel }).first(where: { $0.isVisible }) {
            precondition(dialog.nameFieldStringValue == "MacTempky-diagnostic.json")
            dialog.cancel(nil)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
            precondition(!dialog.isVisible)
            panel.close()
            print("PASS 诊断菜单、保存窗口与取消")
            return
        }
    }
    preconditionFailure("保存窗口未打开")
}
