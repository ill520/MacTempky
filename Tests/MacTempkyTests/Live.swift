import AppKit

// Opt-in end-to-end acceptance on the target Mac. Uses in-process events only.
@MainActor
final class LiveTest: NSObject, NSApplicationDelegate {
    private let delegate = AppDelegate()
    private var stage = 0
    private var strip: NSWindow!
    private var card: NSWindow!
    private var exitRequested = false
    private var deadline = 0.0
    private let center = NSWorkspace.shared.notificationCenter
    private let batteryExpected = Sensor.expectsBattery(.current)

    static func validReadings(_ fields: [String], batteryExpected: Bool) -> Bool {
        // Peak, CPU average, CPU maximum and GPU average are mandatory on every profile.
        func valid(_ text: String, in range: ClosedRange<Double>) -> Bool {
            guard text.hasSuffix("°C"), let value = Double(text.dropLast(2)) else { return false }
            return range.contains(value)
        }
        guard fields.count == 5, fields.prefix(4).allSatisfy({ valid($0, in: Sensor.componentRange) })
        else { return false }
        return (!batteryExpected && fields[4] == "不可用") || valid(fields[4], in: Sensor.batteryRange)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        delegate.applicationDidFinishLaunching(n)
        let panels = NSApp.windows.filter { $0 is NSPanel && $0.styleMask.contains(.nonactivatingPanel) }
        strip = panels.first { $0.contentView?.subviews.contains { $0 is GlowView } == true }
        card = panels.first { $0.contentView?.subviews.contains { $0.toolTip == "收起" } == true }
        precondition(strip.isVisible && !strip.canBecomeKey && !card.canBecomeKey)
        advance(after: 0.55)
    }

    private func advance(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.step() }
    }

    private func clickStrip() {
        let point = NSPoint(x: strip.frame.width / 2, y: strip.frame.height / 2)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: strip.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            strip.sendEvent(event)
        }
    }

    private func testDocking() {
        let keys = ["panel.display", "panel.position", "panel.edge"]
        let defaults = UserDefaults.standard
        let before = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { defaults.set(value, forKey: key) } }
        func send(_ type: NSEvent.EventType, at point: CGPoint) {
            let event = NSEvent.mouseEvent(with: type, location: strip.convertPoint(fromScreen: point),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: strip.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 1)!
            strip.sendEvent(event)
        }
        let area = strip.screen!.visibleFrame
        let middle = CGPoint(x: area.midX, y: area.midY)
        let original = strip.frame
        for interruptedBySleep in [false, true] {
            send(.leftMouseDown, at: CGPoint(x: original.midX, y: original.midY))
            send(.leftMouseDragged, at: middle)
            precondition(!card.isVisible && strip.frame.contains(middle))
            if interruptedBySleep {
                center.post(name: NSWorkspace.willSleepNotification, object: nil)
                center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
                center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
                center.post(name: NSWorkspace.didWakeNotification, object: nil)
            } else {
                NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification,
                                                object: NSApp)
            }
            send(.leftMouseUp, at: middle)
            precondition(card.isVisible && strip.frame == original)
        }
        print("PASS 拖动中断屏、反序休眠唤醒和延迟松手恢复")
        let cases: [(PanelEdge, CGPoint)] = [
            (.left, CGPoint(x: area.minX + 1, y: area.midY)),
            (.top, CGPoint(x: area.midX, y: area.maxY - 1)),
            (.bottom, CGPoint(x: area.midX, y: area.minY + 1)),
            (.right, CGPoint(x: area.maxX - 1, y: area.midY))
        ]
        for (edge, destination) in cases {
            send(.leftMouseDown, at: CGPoint(x: strip.frame.midX, y: strip.frame.midY))
            send(.leftMouseDragged, at: middle)
            precondition(strip.frame.contains(middle) && !card.isVisible)
            send(.leftMouseDragged, at: destination)
            send(.leftMouseUp, at: destination)
            precondition(card.isVisible && !card.isKeyWindow)
            precondition(area.contains(strip.frame) && area.contains(card.frame))
            precondition(!strip.frame.intersects(card.frame))
            precondition((strip.frame.width > strip.frame.height) == edge.horizontal)
            precondition(defaults.string(forKey: "panel.edge") == edge.rawValue)
            let bar = strip.contentView!.subviews.first { $0 is GlowView }!
            precondition((bar.frame.width > bar.frame.height) == edge.horizontal)
            let fold = card.contentView!.subviews.first { $0.toolTip == "收起" } as! NSButton
            let expected = NSImage(systemSymbolName: edge.collapseSymbol, accessibilityDescription: "收起")!
            precondition(fold.image != nil && fold.image?.tiffRepresentation == expected.tiffRepresentation)
            if edge == .bottom {
                let restored = PanelController()
                restored.show()
                defer { restored.close() }
                precondition(NSApp.windows.contains { $0 !== strip && $0.isVisible && $0.frame == strip.frame })
            }
        }
        print("PASS 四边拖动、横竖切换、程序坞与菜单栏可用区、固定面板和恢复停靠位置")
    }

    private func testCardResizing() {
        let original = card.frame
        defer { card.setFrame(original, display: false) }
        let view = card.contentView!
        for size in [CGSize(width: 215, height: 182), PanelLayout.cardSize] {
            card.setFrame(CGRect(origin: original.origin, size: size), display: false)
            view.layoutSubtreeIfNeeded()
            precondition(abs(view.bounds.width - PanelLayout.cardSize.width) < 0.01)
            precondition(abs(view.bounds.height - PanelLayout.cardSize.height) < 0.01)
            for control in view.subviews {
                let frame = control.convert(control.bounds, to: nil)
                precondition(CGRect(origin: .zero, size: size).contains(frame))
                if control is NSButton {
                    let center = CGPoint(x: frame.midX, y: frame.midY)
                    precondition(view.superview?.hitTest(center) === control)
                }
            }
        }
    }

    private func step() {
        defer { stage += 1 }
        let view = card.contentView!
        func readings() -> [String] {
            view.subviews.sorted {
                ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX)
            }.compactMap { ($0 as? NSTextField)?.stringValue }
                .filter { $0.hasSuffix("°C") || $0 == "不可用" }
        }
        switch stage {
        case 0:
            let event = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero,
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: strip.windowNumber, context: nil, eventNumber: 1,
                trackingNumber: 1, userData: nil)!
            strip.contentView!.mouseEntered(with: event)
            precondition(card.isVisible)
            clickStrip()
            precondition(card.isVisible)
            deadline = ProcessInfo.processInfo.systemUptime + 5
            advance(after: 0.2)
        case 1, 2, 3, 5:
            let fields = readings()
            precondition(fields.count == 5 && !card.isKeyWindow)
            let waiting = !Self.validReadings(fields, batteryExpected: batteryExpected)
            if (stage == 1 || stage == 5) && waiting &&
               ProcessInfo.processInfo.systemUptime < deadline {
                // Initial connection and wake both require a fresh inventory of channel metadata.
                stage -= 1
                advance(after: 0.15)
                return
            }
            guard !waiting else {
                print("阶段 \(stage) 未取得有效读数，请先检查机型并尝试 ./test.sh --probe")
                exit(3)
            }
            print("PASS 真机实时读数与部件完整性")
            if stage == 3 {
                let graph = view.subviews.compactMap { $0 as? TemperatureChart }.first!
                precondition(graph.plot?.high != nil && graph.plot?.low != nil)
                precondition(graph.plot!.runs.flatMap { $0 }.count > 1)
                precondition(view.bounds.contains(graph.frame))
                let tiles = view.subviews.filter { $0.frame.size == CGSize(width: 55, height: 55) }
                precondition(tiles.count == 4 && tiles.allSatisfy { $0.frame.maxY < graph.frame.minY })
                center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
                center.post(name: NSWorkspace.willSleepNotification, object: nil)
                center.post(name: NSWorkspace.didWakeNotification, object: nil)
                advance(after: 1.2)
            } else if stage == 5 {
                let graph = view.subviews.compactMap { $0 as? TemperatureChart }.first!
                let until = Date(timeIntervalSinceNow: 1)
                while (graph.plot?.runs.count ?? 0) < 2 && Date() < until {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
                }
                precondition(graph.plot!.runs.count >= 2)
                precondition(graph.plot!.runs.contains { $0.first?.followsSleep == true })
                if batteryExpected { precondition(!graph.plot!.bridges.isEmpty) }
                let local = CGPoint(x: 120, y: 46)
                let event = NSEvent.mouseEvent(with: .mouseMoved, location: graph.convert(local, to: nil),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: card.windowNumber,
                    context: nil, eventNumber: 7, clickCount: 0, pressure: 0)!
                card.sendEvent(event)
                precondition(graph.cursorX.map { abs($0 - local.x) < 0.1 } == true, "面板未转发图表坐标")
                graph.displayIfNeeded()
                view.mouseExited(with: event)
                precondition(graph.cursorX == nil)
                print("PASS 四方块、实时曲线、模拟休眠恢复和轴坐标绘制")
                testDocking()
                clickStrip()
                precondition(!card.isVisible)
                testCardResizing()
                clickStrip()
                precondition(card.isVisible)
                let quit = view.subviews.compactMap { $0 as? NSButton }.first { $0.title == "退出" }!
                exitRequested = true
                advance(after: 2)
                quit.performClick(nil)
            } else {
                advance(after: 1)
            }
        case 4:
            precondition(readings() == Array(repeating: "不可用", count: 5))
            deadline = ProcessInfo.processInfo.systemUptime + 5
            center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
            advance(after: 0.65)
        default:
            preconditionFailure("退出失败")
        }
    }

    func applicationWillTerminate(_ n: Notification) {
        delegate.applicationWillTerminate(n)
        precondition(exitRequested && !strip.isVisible && !card.isVisible)
        print("PASS 真机采样、悬停、固定、模拟休眠恢复、收起和退出")
    }
}
