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

struct PanelLayout {
    static let cardSize = CGSize(width: 262, height: 222)
    let handle: CGRect
    let bar: CGRect
    let card: CGRect

    init(visible: CGRect, screen: CGSize, millimeters: CGSize, scale: CGFloat, fraction: CGFloat) {
        // Match the display orientation even when EDID reports the unrotated dimensions.
        let rotated = (screen.width > screen.height) != (millimeters.width > millimeters.height)
        let mm = rotated ? millimeters.width : millimeters.height
        let density = screen.height / mm
        let pointsPerMM = (1...16).contains(density) ? density : 4
        func snapped(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let width = max(3, snapped(1.5 * pointsPerMM))
        let height = min(visible.height, snapped(20 * pointsPerMM))
        let target = visible.minY + visible.height * min(1, max(0, fraction))
        func bottom(_ h: CGFloat) -> CGFloat {
            let margin = min(6, max(0, (visible.height - h) / 2))
            return min(visible.maxY - h - margin, max(visible.minY + margin, snapped(target - h / 2)))
        }
        handle = CGRect(x: visible.maxX - width - 8, y: bottom(height), width: width + 8, height: height)
        bar = CGRect(x: 4, y: 0, width: width, height: height)
        let size = Self.cardSize
        card = CGRect(x: handle.minX - 8 - size.width, y: bottom(size.height), width: size.width, height: size.height)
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
            controller?.beginDrag()
        }
    }
    override func mouseDragged(with event: NSEvent) { controller?.drag() }
    override func mouseUp(with event: NSEvent) { controller?.endDrag() }
    override func rightMouseDown(with event: NSEvent) { controller?.menu(event, in: self) }
    override func accessibilityPerformPress() -> Bool {
        controller?.toggle()
        return true
    }
}

private final class DetailCard: PanelSurface {
    private let pin = NSButton()
    private let source = NSTextField(labelWithString: "")
    private let peak = NSTextField(labelWithString: "")
    private var values = [NSTextField]()
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: CGRect(origin: .zero, size: PanelLayout.cardSize))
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
        label(NSTextField(labelWithString: "实时温度"), CGRect(x: 17, y: 13, width: 108, height: 24), size: 16)
        let exit = NSButton(title: "退出", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        let fold = NSButton(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "收起")!,
                            target: self, action: #selector(collapse))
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
        label(source, CGRect(x: 17, y: 41, width: 154, height: 19), size: 12)
        source.textColor = NSColor(white: 0.8, alpha: 1)
        label(peak, CGRect(x: 172, y: 40, width: 73, height: 20), size: 13, numeric: true)
        let rule = NSBox(frame: CGRect(x: 18, y: 66, width: 226, height: 1))
        rule.boxType = .separator
        addSubview(rule)

        let rows = [("cpu", "CPU 平均"), ("arrow.up.to.line", "CPU 最高"),
                    ("square.3.layers.3d", "GPU 平均"), ("battery.75", "电池温度")]
        for (index, row) in rows.enumerated() {
            let y = CGFloat(81 + index * 35)
            let icon = NSImageView(frame: CGRect(x: 18, y: y, width: 19, height: 19))
            icon.image = NSImage(systemSymbolName: row.0, accessibilityDescription: nil)
            icon.contentTintColor = NSColor(white: 0.83, alpha: 1)
            addSubview(icon)
            let name = NSTextField(labelWithString: row.1)
            label(name, CGRect(x: 45, y: y, width: 103, height: 22), size: 14)
            if index == 3 { name.toolTip = "电池有效测点中的最高温度" }
            let value = NSTextField(labelWithString: "")
            label(value, CGRect(x: 148, y: y - 1, width: 97, height: 23), size: 16, numeric: true)
            values.append(value)
        }
    }

    required init?(coder: NSCoder) { nil }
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
        let prefix = report?.support == .experimental ? "实验最高" : "全机最高"
        source.stringValue = origin.map { prefix + " · " + $0 } ?? report?.status ?? "等待读数"
        source.toolTip = source.stringValue
        let data = [reading?.peak, reading?.cpuAverage, reading?.cpuMax, reading?.gpuAverage, reading?.battery]
        for (field, value) in zip([peak] + values, data) {
            field.stringValue = value.map { String(format: "%.1f°C", $0) } ?? "不可用"
            field.textColor = value.map { Palette.color($0) } ?? .lightGray
        }
    }
}

@MainActor
final class PanelController: NSObject {
    private let handle = PanelSurface(frame: CGRect(x: 0, y: 0, width: 16, height: 100))
    private let glow = GlowView(frame: CGRect(x: 4, y: 0, width: 8, height: 100))
    private let detail = DetailCard()
    private let stripWindow: OverlayPanel
    private let cardWindow: OverlayPanel
    private var mode: PanelMode = .idle
    private var latest: Reading?
    private var display = UserDefaults.standard.string(forKey: "panel.display")
    private var position = UserDefaults.standard.object(forKey: "panel.position") as? Double ?? 0.5
    private var press: CGPoint?
    private var initialCenter: CGFloat = 0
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
        NotificationCenter.default.addObserver(self, selector: #selector(reposition),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func show() {
        reposition()
        stripWindow.orderFrontRegardless()
    }

    func close() {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        NotificationCenter.default.removeObserver(self)
        cardWindow.close()
        stripWindow.close()
    }

    func update(_ reading: Reading) {
        latest = reading
        glow.update(reading.peak)
        handle.setAccessibilityValue(reading.peak.map { String(format: "%.1f°C", $0) } ?? "不可用")
        if mode.expanded { detail.update(reading) }
    }

    func setPaused(_ paused: Bool) {
        glow.setPaused(paused)
        if !paused { reposition() }
    }

    @objc private func reposition() {
        guard let screen = NSScreen.screens.first(where: { $0.displayKey == display }) ?? NSScreen.screens.first
        else { return }
        let layout = PanelLayout(visible: screen.visibleFrame, screen: screen.frame.size,
                                 millimeters: CGDisplayScreenSize(screen.displayID),
                                 scale: screen.backingScaleFactor, fraction: position)
        stripWindow.setFrame(layout.handle, display: true)
        glow.frame = layout.bar
        cardWindow.setFrame(layout.card, display: true)
    }

    private func render() {
        if mode.expanded {
            detail.setPinned(mode == .pinned)
            detail.update(latest)
            cardWindow.orderFrontRegardless()
        } else {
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

    fileprivate func beginDrag() {
        press = NSEvent.mouseLocation
        initialCenter = stripWindow.frame.midY
    }

    fileprivate func drag() {
        let point = NSEvent.mouseLocation
        guard let press, dragging || hypot(point.x - press.x, point.y - press.y) > 3,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
        dragging = true
        let area = screen.visibleFrame
        let y = initialCenter + point.y - press.y
        position = min(1, max(0, (y - area.minY) / max(1, area.height)))
        display = screen.displayKey
        reposition()
    }

    fileprivate func endDrag() {
        guard press != nil else { return }
        press = nil
        if dragging {
            dragging = false
            save()
            scheduleLeave()
        } else {
            toggle()
        }
    }

    private func save() {
        UserDefaults.standard.set(position, forKey: "panel.position")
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
