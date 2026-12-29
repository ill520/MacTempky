import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: PanelController?
    private lazy var sampling = Sampling { [weak self] in self?.panel?.update($0) }
    private var sleeping = false
    private var displaysAsleep = false
    private var suspended = false
    private var sleptDuringPause = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(powerChanged(_:)), name: name, object: nil)
        }
        let panel = PanelController()
        self.panel = panel
        panel.show()
        panel.update(.missing)
        sampling.resume()
    }

    @objc private func powerChanged(_ event: Notification) {
        switch event.name {
        case NSWorkspace.willSleepNotification:
            sleeping = true
            sleptDuringPause = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.screensDidSleepNotification: displaysAsleep = true
        case NSWorkspace.screensDidWakeNotification: displaysAsleep = false
        default: return
        }
        let pause = sleeping || displaysAsleep
        guard suspended != pause else { return }
        suspended = pause
        if pause {
            sampling.suspend()
            panel?.setPaused(true)
            panel?.update(.missing)
        } else {
            panel?.setPaused(false, afterSleep: sleptDuringPause)
            sleptDuringPause = false
            sampling.resume()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        sampling.suspend()
        panel?.close()
    }
}

#if !MACTEMPKY_TESTS
@main
enum MacTempky {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == SensorService.argument {
            SensorService.run()
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
