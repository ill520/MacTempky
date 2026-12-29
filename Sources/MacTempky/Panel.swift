import AppKit

enum PanelMode {
    case idle, preview, pinned, dismissed

    var expanded: Bool { self == .preview || self == .pinned }

    mutating func enter() {
        if self == .idle { self = .preview }
    }

    mutating func leave() {
        if self != .pinned { self = .idle }
    }

    mutating func click() {
        self = self == .pinned ? .dismissed : .pinned
    }
}

enum PanelEdge: String, CaseIterable {
    case right, left, top, bottom

    var horizontal: Bool { self == .top || self == .bottom }

    var collapseSymbol: String {
        switch self {
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .top: return "chevron.up"
        case .bottom: return "chevron.down"
        }
    }

    func distance(to point: CGPoint, in area: CGRect) -> CGFloat {
        switch self {
        case .left: return max(0, point.x - area.minX)
        case .right: return max(0, area.maxX - point.x)
        case .top: return max(0, area.maxY - point.y)
        case .bottom: return max(0, point.y - area.minY)
        }
    }

    func nearest(to point: CGPoint, in area: CGRect) -> Self {
        // At a corner keep the current orientation until the other edge wins clearly.
        let best = Self.allCases.min { $0.distance(to: point, in: area) < $1.distance(to: point, in: area) }!
        return distance(to: point, in: area) <= best.distance(to: point, in: area) + 10 ? self : best
    }

    func fraction(at point: CGPoint, in area: CGRect) -> CGFloat {
        let ratio = horizontal ? (point.x - area.minX) / max(1, area.width)
                               : (point.y - area.minY) / max(1, area.height)
        return min(1, max(0, ratio))
    }
}

struct PanelLayout {
    static let cardSize = CGSize(width: 262, height: 222)
    let handle: CGRect
    let bar: CGRect
    let card: CGRect

    init(visible: CGRect, screen: CGSize, millimeters: CGSize, scale: CGFloat, fraction: CGFloat,
         edge: PanelEdge = .right, floatingAt point: CGPoint? = nil) {
        // Match the display orientation even when EDID reports the unrotated dimensions.
        let rotated = (screen.width > screen.height) != (millimeters.width > millimeters.height)
        let mm = rotated ? millimeters.width : millimeters.height
        let density = screen.height / mm
        let pointsPerMM = (1...16).contains(density) ? density : 4
        func snapped(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        // Leave the outermost pixels to system gestures, including the hidden Dock.
        let area = visible.insetBy(dx: min(3, visible.width / 4), dy: min(3, visible.height / 4))
        let depth = edge.horizontal ? area.height : area.width
        let across = min(depth / 2, max(3, snapped(1.5 * pointsPerMM)) + 8)
        let length = min(edge.horizontal ? area.width : area.height, snapped(20 * pointsPerMM))
        let w = edge.horizontal ? length : across
        let h = edge.horizontal ? across : length
        let t = min(1, max(0, fraction))
        func clamped(_ rect: CGRect) -> CGRect {
            var result = rect
            result.origin.x = max(area.minX, min(area.maxX - rect.width, snapped(rect.minX)))
            result.origin.y = max(area.minY, min(area.maxY - rect.height, snapped(rect.minY)))
            return result
        }
        var x = visible.minX + t * visible.width - w / 2
        var y = visible.minY + t * visible.height - h / 2
        switch edge {
        case .left: x = area.minX
        case .right: x = area.maxX - w
        case .top: y = area.maxY - h
        case .bottom: y = area.minY
        }
        if let point {
            x = point.x - w / 2
            y = point.y - h / 2
        }
        handle = clamped(CGRect(x: x, y: y, width: w, height: h))
        let padding = min(4, across * 0.4)
        bar = CGRect(x: 0, y: 0, width: w, height: h)
            .insetBy(dx: edge.horizontal ? 0 : padding, dy: edge.horizontal ? padding : 0)
        // Reserve the strip and gap before fitting the card along both axes.
        let gap = min(8, depth / 4)
        let remaining = depth - across - gap
        let maxWidth = edge.horizontal ? area.width : remaining
        let maxHeight = edge.horizontal ? remaining : area.height
        let base = Self.cardSize
        let fit = min(1, maxWidth / base.width, maxHeight / base.height)
        let size = CGSize(width: floor(base.width * fit * scale) / scale,
                          height: floor(base.height * fit * scale) / scale)
        var origin = CGPoint(x: handle.midX - size.width / 2, y: handle.midY - size.height / 2)
        switch edge {
        case .left: origin.x = handle.maxX + gap
        case .right: origin.x = handle.minX - gap - size.width
        case .top: origin.y = handle.minY - gap - size.height
        case .bottom: origin.y = handle.maxY + gap
        }
        card = clamped(CGRect(origin: origin, size: size))
    }
}

// Keep the saved preference while an external display is unplugged or asleep.
enum DisplayChoice {
    static func index(preferred: String?, keys: [String?]) -> Int? {
        if let preferred, let match = keys.firstIndex(of: preferred) { return match }
        return keys.indices.first
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            ?? CGMainDisplayID()
    }

    var displayKey: String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // Non-key panels may skip delivery of mouseMoved to the hit-tested subview.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .mouseMoved, let card = contentView as? DetailCard {
            card.chart.track(event)
        }
        super.sendEvent(event)
    }

    init(_ surface: PanelSurface) {
        super.init(contentRect: surface.bounds, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        acceptsMouseMovedEvents = true
        contentView = surface
    }
}

private class PanelSurface: NSView {
    weak var controller: PanelController?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited,
                                                              .activeAlways], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let view = super.hitTest(point) else { return nil }
        return view is NSButton ? view : self
    }

    override func mouseEntered(with event: NSEvent) { controller?.enter() }
    override func mouseExited(with event: NSEvent) { controller?.scheduleLeave() }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
        } else {
            controller?.beginDrag(at: globalPoint(event), from: self)
        }
    }
    private func globalPoint(_ event: NSEvent) -> CGPoint {
        event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }
    override func mouseDragged(with event: NSEvent) { controller?.drag(to: globalPoint(event)) }
    override func mouseUp(with event: NSEvent) { controller?.endDrag(at: globalPoint(event)) }
    override func rightMouseDown(with event: NSEvent) { controller?.menu(event, in: self) }
    override func accessibilityPerformPress() -> Bool {
        controller?.toggle()
        return true
    }
}

private final class DetailCard: PanelSurface {
    private let pin = NSButton()
    private let fold = NSButton()
    private var foldEdge: PanelEdge?
    private let source = NSTextField(labelWithString: "")
    private let peak = NSTextField(labelWithString: "")
    let chart = TemperatureChart(frame: CGRect(x: 12, y: 116, width: 238, height: 97))
    private var values = [NSTextField]()
    override var isFlipped: Bool { true }

    // PanelSurface owns hit testing so dragging over the graph still moves the panel.
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        chart.track(event)
    }
    override func mouseExited(with event: NSEvent) {
        chart.clearCursor()
        super.mouseExited(with: event)
    }

    init() {
        super.init(frame: CGRect(origin: .zero, size: PanelLayout.cardSize))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved], owner: self))
        autoresizesSubviews = false
        appearance = NSAppearance(named: .darkAqua)
        let background = CAGradientLayer()
        background.colors = [NSColor(srgbRed: 0.16, green: 0.20, blue: 0.28, alpha: 0.99).cgColor,
                             NSColor(srgbRed: 0.08, green: 0.12, blue: 0.19, alpha: 0.99).cgColor]
        background.cornerRadius = 17
        background.cornerCurve = .continuous
        background.borderWidth = 1
        background.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        layer = background
        wantsLayer = true

        func label(_ field: NSTextField, _ frame: CGRect, size: CGFloat, numeric: Bool = false) {
            field.frame = frame
            field.font = numeric ? .monospacedDigitSystemFont(ofSize: size, weight: .semibold)
                                 : .systemFont(ofSize: size, weight: .medium)
            field.alignment = numeric ? .right : .left
            field.textColor = .white
            field.lineBreakMode = .byTruncatingTail
            addSubview(field)
        }
        label(NSTextField(labelWithString: "实时温度"), CGRect(x: 12, y: 9, width: 66, height: 21), size: 15)
        let exit = NSButton(title: "退出", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        fold.target = self
        fold.action = #selector(collapse)
        fold.imagePosition = .imageOnly
        pointTo(.right)
        pin.target = self
        pin.action = #selector(togglePin)
        exit.toolTip = "退出 MacTempky"
        fold.toolTip = "收起"
        for (button, x) in [(pin, 143), (fold, 174), (exit, 206)] {
            button.frame = CGRect(x: x, y: 9, width: button === exit ? 44 : 30, height: 29)
            button.isBordered = false
            button.contentTintColor = .white
            button.font = .systemFont(ofSize: 12)
            button.setAccessibilityLabel(button.toolTip)
            addSubview(button)
        }
        label(source, CGRect(x: 12, y: 30, width: 229, height: 16), size: 10.5)
        source.textColor = NSColor(white: 0.77, alpha: 1)
        label(peak, CGRect(x: 80, y: 9, width: 64, height: 21), size: 15, numeric: true)
        peak.alignment = .left
        peak.setAccessibilityLabel("当前最高温度")
        for (index, title) in ["CPU 平均", "CPU 最高", "GPU 平均", "电池温度"].enumerated() {
            let x = CGFloat(12 + index * 61)
            let tile = NSView(frame: CGRect(x: x, y: 50, width: 55, height: 55))
            tile.wantsLayer = true
            tile.layer?.cornerRadius = 10
            tile.layer?.cornerCurve = .continuous
            tile.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.065).cgColor
            tile.layer?.borderWidth = 0.5
            tile.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
            addSubview(tile)
            let name = NSTextField(labelWithString: title)
            label(name, CGRect(x: x, y: 59, width: 55, height: 15), size: 10)
            name.alignment = .center
            name.textColor = NSColor(white: 0.82, alpha: 1)
            if index == 3 { name.toolTip = "电池有效测点中的最高温度" }
            let value = NSTextField(labelWithString: "")
            label(value, CGRect(x: x, y: 77, width: 55, height: 20), size: 13, numeric: true)
            value.alignment = .center
            value.setAccessibilityLabel(title)
            values.append(value)
        }
        addSubview(chart)
    }

    required init?(coder: NSCoder) { nil }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // Use one coordinate system for drawing and hit-testing, including on a small display.
        if bounds.size != PanelLayout.cardSize { setBoundsSize(PanelLayout.cardSize) }
    }

    func pointTo(_ edge: PanelEdge) {
        guard foldEdge != edge else { return }
        foldEdge = edge
        fold.image = NSImage(systemSymbolName: edge.collapseSymbol, accessibilityDescription: "收起")
    }

    @objc private func collapse() { controller?.collapse() }
    @objc private func togglePin() { controller?.toggle() }

    func setPinned(_ pinned: Bool) {
        let title = pinned ? "取消固定并收起" : "固定展开"
        pin.image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: title)
        pin.toolTip = title
        pin.setAccessibilityLabel(title)
    }

    func update(_ reading: Reading?) {
        let origin = reading?.peak == nil ? nil : reading?.source
        let report = reading?.diagnostic
        let prefix = report?.state == .partial ? "部分测点" :
            (report?.support == .experimental ? "实验最高" : "全机最高")
        source.stringValue = origin.map { prefix + " · " + $0 } ?? report?.status ?? "等待读数"
        source.toolTip = source.stringValue
        let data = [reading?.peak, reading?.cpuAverage, reading?.cpuMax, reading?.gpuAverage, reading?.battery]
        for (field, value) in zip([peak] + values, data) {
            field.stringValue = value.map { String(format: "%.1f°C", $0) } ?? "不可用"
            let wide = field.stringValue.count >= 7
            let size: CGFloat = field === peak ? (wide ? 13 : 15) : (wide ? 10.5 : 13)
            field.font = .monospacedDigitSystemFont(ofSize: size, weight: .semibold)
            field.textColor = value.map { Palette.color($0) } ?? .lightGray
        }
    }
}

@MainActor
final class PanelController: NSObject {
    private let handle = PanelSurface(frame: CGRect(x: 0, y: 0, width: 16, height: 100))
    private let glow = GlowView(frame: CGRect(x: 4, y: 0, width: 8, height: 100))
    private let detail = DetailCard()
    private let history = TemperatureHistory()
    private let stripWindow: OverlayPanel
    private let cardWindow: OverlayPanel
    private var mode: PanelMode = .idle
    private var latest: Reading?
    private var display = UserDefaults.standard.string(forKey: "panel.display")
    private var position = UserDefaults.standard.object(forKey: "panel.position") as? Double ?? 0.5
    private var edge = PanelEdge(rawValue: UserDefaults.standard.string(forKey: "panel.edge") ?? "") ?? .right
    private var press: CGPoint?
    private var dragOrigin: (String?, Double, PanelEdge)?
    private var grabOffset = CGPoint.zero
    private var originEdge = PanelEdge.right
    private var fromStrip = false
    private var dragging = false
    private var inMenu = false

    override init() {
        stripWindow = OverlayPanel(handle)
        cardWindow = OverlayPanel(detail)
        super.init()
        handle.controller = self
        detail.controller = self
        handle.wantsLayer = true
        handle.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
        handle.addSubview(glow)
        handle.setAccessibilityElement(true)
        handle.setAccessibilityRole(.button)
        handle.setAccessibilityLabel("MacTempky 温度详情")
        cardWindow.hasShadow = true
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(reposition),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    func show() {
        reposition()
        stripWindow.orderFrontRegardless()
    }

    func close() {
        history.flush()
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        cardWindow.close()
        stripWindow.close()
    }

    func update(_ reading: Reading) {
        latest = reading
        history.record(reading.peak, battery: reading.battery)
        // Recheck the work area on the existing sampling cadence when Dock settings change.
        if !dragging, stripWindow.isVisible { reposition() }
        glow.update(reading.peak)
        handle.setAccessibilityValue(reading.peak.map { String(format: "%.1f°C", $0) } ?? "不可用")
        if mode.expanded { refreshDetail() }
    }

    private func refreshDetail() {
        detail.update(latest)
        history.snapshot { [weak self] plot in
            guard let self, self.mode.expanded else { return }
            self.detail.chart.present(plot)
        }
    }

    func setPaused(_ paused: Bool, afterSleep: Bool = false) {
        if paused {
            cancelDrag()
            history.flush()
        }
        glow.setPaused(paused)
        if !paused {
            if afterSleep { history.didWake() }
            reposition()
        }
    }

    // Screen changes and sleep may swallow mouseUp. Never persist an unfinished drop.
    private func cancelDrag() {
        guard let origin = dragOrigin else { return }
        (display, position, edge) = origin
        dragOrigin = nil
        press = nil
        dragging = false
        render()
        scheduleLeave()
    }

    @objc private func displaysChanged() {
        cancelDrag()
        reposition()
    }

    @objc private func reposition() {
        guard !dragging else { return }
        let screens = NSScreen.screens
        guard let index = DisplayChoice.index(preferred: display, keys: screens.map({ $0.displayKey })),
              !screens[index].visibleFrame.isEmpty else { return }
        place(on: screens[index])
    }

    private func place(on screen: NSScreen, floatingAt point: CGPoint? = nil) {
        let layout = PanelLayout(visible: screen.visibleFrame, screen: screen.frame.size,
                                 millimeters: CGDisplayScreenSize(screen.displayID),
                                 scale: screen.backingScaleFactor, fraction: position,
                                 edge: edge, floatingAt: point)
        if stripWindow.frame != layout.handle { stripWindow.setFrame(layout.handle, display: true) }
        if glow.frame != layout.bar {
            glow.frame = layout.bar
            glow.needsLayout = true
            glow.layoutSubtreeIfNeeded()
        }
        if cardWindow.frame != layout.card { cardWindow.setFrame(layout.card, display: true) }
        detail.pointTo(edge)
    }

    private func render() {
        if mode.expanded {
            detail.setPinned(mode == .pinned)
            refreshDetail()
            cardWindow.orderFrontRegardless()
        } else {
            detail.chart.clearCursor()
            cardWindow.orderOut(nil)
        }
    }

    func toggle() {
        mode.click()
        render()
        scheduleLeave()
    }

    fileprivate func collapse() {
        mode = .dismissed
        render()
        scheduleLeave()
    }

    fileprivate func enter() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(leave), object: nil)
        guard mode == .idle, !dragging, !inMenu else { return }
        mode.enter()
        render()
    }

    fileprivate func scheduleLeave() {
        // Bridge the small gap between the two windows without a global mouse monitor.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(leave), object: nil)
        perform(#selector(leave), with: nil, afterDelay: 0.18)
    }

    @objc private func leave() {
        let point = NSEvent.mouseLocation
        guard !inMenu, press == nil, mode != .pinned, !stripWindow.frame.contains(point),
              !(mode.expanded && cardWindow.frame.contains(point)) else { return }
        mode.leave()
        render()
    }

    fileprivate func beginDrag(at point: CGPoint, from surface: NSView) {
        dragOrigin = (display, position, edge)
        press = point
        fromStrip = surface === handle
        originEdge = edge
        grabOffset = CGPoint(x: stripWindow.frame.midX - point.x, y: stripWindow.frame.midY - point.y)
    }

    fileprivate func drag(to point: CGPoint, dropping: Bool = false) {
        guard let press, dragging || hypot(point.x - press.x, point.y - press.y) > 3,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? stripWindow.screen
        else { return }
        if !dragging && fromStrip { cardWindow.orderOut(nil) }
        dragging = true
        let area = screen.visibleFrame
        let next = edge.nearest(to: point, in: area)
        let snap = dropping || next.distance(to: point, in: area) <= 32
        // Dragging a detail card only slides it along the current edge.
        if fromStrip && snap { edge = next }
        var center = point
        if edge.horizontal == originEdge.horizontal {
            if fromStrip || edge.horizontal { center.x += grabOffset.x }
            if fromStrip || !edge.horizontal { center.y += grabOffset.y }
        }
        position = edge.fraction(at: center, in: area)
        display = screen.displayKey
        place(on: screen, floatingAt: fromStrip && !snap ? center : nil)
    }

    fileprivate func endDrag(at point: CGPoint) {
        guard press != nil else { return }
        dragOrigin = nil
        if dragging { drag(to: point, dropping: true) }
        press = nil
        if dragging {
            dragging = false
            save()
            if !stripWindow.frame.contains(point) && fromStrip { mode.leave() }
            render()
            scheduleLeave()
        } else {
            toggle()
        }
    }

    private func save() {
        UserDefaults.standard.set(position, forKey: "panel.position")
        UserDefaults.standard.set(edge.rawValue, forKey: "panel.edge")
        UserDefaults.standard.set(display, forKey: "panel.display")
    }

    @objc private func exportReport() {
        let snapshot = latest?.diagnostic ?? Diagnostic(.current, state: .checking)
        snapshot.export()
    }

    @objc private func selectScreen(_ sender: NSMenuItem) {
        display = sender.representedObject as? String
        save()
        reposition()
    }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        let status = latest?.diagnostic?.status ?? "等待读数"
        menu.addItem(withTitle: "MacTempky · " + status, action: nil, keyEquivalent: "")
        menu.addItem(withTitle: "导出兼容性报告…", action: #selector(exportReport),
                     keyEquivalent: "").target = self
        menu.addItem(.separator())
        if NSScreen.screens.count > 1 {
            for screen in NSScreen.screens {
                let item = menu.addItem(withTitle: "移到 " + screen.localizedName,
                                        action: #selector(selectScreen(_:)), keyEquivalent: "")
                item.target = self
                item.state = screen == stripWindow.screen ? .on : .off
                item.representedObject = screen.displayKey
            }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "退出 MacTempky", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q").target = NSApp
        return menu
    }

    fileprivate func menu(_ event: NSEvent, in view: NSView) {
        inMenu = true
        NSMenu.popUpContextMenu(contextMenu(), with: event, for: view)
        inMenu = false
        scheduleLeave()
    }
}
