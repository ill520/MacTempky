import AppKit

@MainActor
func runPanelTests() {
    precondition(DisplayChoice.index(preferred: "external", keys: []) == nil)
    precondition(DisplayChoice.index(preferred: "external", keys: ["internal"]) == 0)
    precondition(DisplayChoice.index(preferred: "external", keys: ["internal", "external"]) == 1)
    precondition(DisplayChoice.index(preferred: "external", keys: ["external", "internal"]) == 0)
    precondition(DisplayChoice.index(preferred: nil, keys: ["internal", nil]) == 0)
    var mode = PanelMode.idle
    precondition(!mode.expanded)
    mode.enter()
    precondition(mode == .preview && mode.expanded)
    mode.leave()
    precondition(mode == .idle)
    mode.enter()
    mode.click()
    mode.leave()
    precondition(mode == .pinned && mode.expanded)
    mode.click()
    mode.enter()
    precondition(mode == .dismissed && !mode.expanded)
    mode.leave()
    mode.click()
    precondition(mode == .pinned)

    let frame = CGRect(x: -1440, y: -110, width: 1440, height: 820)
    let screen = CGSize(width: 1440, height: 900)
    let mm = CGSize(width: 288, height: 180)
    for fraction: CGFloat in [-1, 0, 0.5, 1, 2] {
        let layout = PanelLayout(visible: frame, screen: screen, millimeters: mm, scale: 2, fraction: fraction)
        precondition(frame.contains(layout.handle) && frame.contains(layout.card))
        precondition(layout.card.size == PanelLayout.cardSize)
        precondition(layout.handle.maxX == frame.maxX - 3 && layout.card.maxX < layout.handle.minX)
        precondition(layout.bar.size == CGSize(width: 7.5, height: 100))
        if fraction == 0.5 {
            precondition(layout.handle.midY == frame.midY && layout.card.midY == frame.midY)
        }
    }
    let rotated = PanelLayout(visible: frame, screen: CGSize(width: 900, height: 1440),
                              millimeters: mm, scale: 1, fraction: 0)
    precondition(rotated.bar.size == CGSize(width: 8, height: 100))
    let fallback = PanelLayout(visible: frame, screen: screen, millimeters: .zero, scale: 2, fraction: 1)
    precondition(fallback.bar.size == CGSize(width: 6, height: 80))

    // Simulate a menu bar, a Dock on any supported side, and a second display left of origin.
    for area in [frame, frame.insetBy(dx: 86, dy: 0),
                 CGRect(x: 0, y: 91, width: 1280, height: 676),
                 CGRect(x: 112, y: 0, width: 1168, height: 746)] {
        for edge in PanelEdge.allCases {
            for t: CGFloat in [-1, 0, 0.3, 0.5, 1, 2] {
                let layout = PanelLayout(visible: area, screen: screen, millimeters: mm,
                                         scale: 2, fraction: t, edge: edge)
                let handle = layout.handle, card = layout.card
                precondition(area.insetBy(dx: 3, dy: 3).contains(handle))
                precondition(area.contains(card) && !handle.intersects(card))
                precondition((layout.bar.width > layout.bar.height) == edge.horizontal)
                precondition(handle.size.width >= layout.bar.width && handle.size.height >= layout.bar.height)
                switch edge {
                case .left: precondition(card.minX > handle.maxX && handle.minX == area.minX + 3)
                case .right: precondition(card.maxX < handle.minX && handle.maxX == area.maxX - 3)
                case .top: precondition(card.maxY < handle.minY && handle.maxY == area.maxY - 3)
                case .bottom: precondition(card.minY > handle.maxY && handle.minY == area.minY + 3)
                }
                let point = CGPoint(x: handle.midX, y: handle.midY)
                precondition(PanelEdge.right.nearest(to: point, in: area) == edge)
                if (0.1...0.9).contains(t) {
                    precondition(abs(edge.fraction(at: point, in: area) - t) < 0.001)
                }
            }
        }
    }
    let corner = CGPoint(x: frame.minX + 7, y: frame.maxY - 3)
    precondition(PanelEdge.left.nearest(to: corner, in: frame) == .left)
    precondition(PanelEdge.top.nearest(to: corner, in: frame) == .top)
    let mid = CGPoint(x: frame.midX, y: frame.midY)
    let free = PanelLayout(visible: frame, screen: screen, millimeters: mm, scale: 2,
                           fraction: 1, edge: .top, floatingAt: mid)
    precondition(free.handle.midX == mid.x && abs(free.handle.midY - mid.y) <= 0.25)

    let symbols: [PanelEdge: String] = [.top: "chevron.up", .bottom: "chevron.down",
                                        .left: "chevron.left", .right: "chevron.right"]
    for edge in PanelEdge.allCases {
        precondition(edge.collapseSymbol == symbols[edge])
        for (width, height) in [(640, 240), (265, 580), (1024, 212), (210, 180), (48, 40)] {
            let area = CGRect(x: -900, y: 78, width: width, height: height)
            let safe = area.insetBy(dx: 3, dy: 3)
            for scale: CGFloat in [1, 2] {
                for t: CGFloat in [0, 0.5, 1] {
                    let layout = PanelLayout(visible: area, screen: screen, millimeters: mm,
                                             scale: scale, fraction: t, edge: edge)
                    let handle = layout.handle, card = layout.card
                    precondition(safe.contains(handle) && safe.contains(card) && !card.isEmpty)
                    let gap: CGFloat
                    switch edge {
                    case .left: gap = card.minX - handle.maxX
                    case .right: gap = handle.minX - card.maxX
                    case .top: gap = handle.minY - card.maxY
                    case .bottom: gap = card.minY - handle.maxY
                    }
                    precondition(gap >= 8)
                    let base = PanelLayout.cardSize
                    precondition(abs(card.width / base.width - card.height / base.height) < 0.005)
                    if min(width, height) >= 212 { precondition(card.height >= 180) }
                }
            }
        }
    }

    let complete = ["55.1°C", "45.6°C", "55.1°C", "41.2°C", "32.0°C"]
    precondition(LiveTest.validReadings(complete, batteryExpected: true))
    for missing in complete.indices {
        var fields = complete
        fields[missing] = "不可用"
        precondition(!LiveTest.validReadings(fields, batteryExpected: true))
        precondition(LiveTest.validReadings(fields, batteryExpected: false) == (missing == 4))
    }
    precondition(!LiveTest.validReadings(["55.1°C", "不可用", "不可用", "不可用", "不可用"],
                                         batteryExpected: false))
    precondition(!LiveTest.validReadings(["55.1°C", "45.6°C", "55.1°C", "nan°C", "32.0°C"],
                                         batteryExpected: true))
}
