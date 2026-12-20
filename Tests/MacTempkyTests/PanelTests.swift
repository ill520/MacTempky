import AppKit

@MainActor
func runPanelTests() {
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
}
