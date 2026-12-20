import AppKit

@main enum Tests {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        runSensorTests()
        runHardwareTests()
        try runDiagnosticTests()
        print("PASS 诊断导出与字段范围")
        print("PASS 传感器")
        runSamplingTests()
        print("PASS 定时读取、超时和恢复")
        runGlowTests()
        print("PASS 温度条")
        runPanelTests()
        print("PASS 悬浮窗")
        if CommandLine.arguments.contains("--dialog") {
            app.finishLaunching()
            runSaveDialogTest()
        }
        if CommandLine.arguments.contains("--probe") {
            guard Hardware.current.support != .unsupported else {
                print("当前机型不在实验范围内")
                exit(2)
            }
            // Exercise discovery even on a Mac with a verified profile.
            let probe = Sensor(hardware: Hardware(model: "Mac0,0", chip: Hardware.current.chip))
            defer { probe.close() }
            var found = false
            for n in 1...6 {
                let reading = probe.read()
                let keys = probe.active
                print("实验采样", n, "发现", probe.inventory.count, "CPU", keys.cpu.count,
                      "GPU", keys.gpu.count, "电池", keys.battery.count)
                if reading.peak != nil { found = true }
                if n < 6 { Thread.sleep(forTimeInterval: 1) }
            }
            if !found { print("未取得通过校验的温度"); exit(3) }
        }
        if CommandLine.arguments.contains("--live") {
            let test = LiveTest()
            app.delegate = test
            withExtendedLifetime(test) { app.run() }
        }
    }
}
