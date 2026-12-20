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
        precondition(layout.handle.maxX == frame.maxX && layout.card.maxX < layout.handle.minX)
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
}
