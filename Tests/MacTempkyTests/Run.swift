import AppKit

@main enum Tests {
    @MainActor static func main() throws {
        if let argument = CommandLine.arguments.dropFirst().first {
            if argument == SensorService.argument {
                SensorService.run()
                return
            }
            if argument == "--experimental-worker" {
                let host = Hardware.current
                let sensor = Sensor(hardware: host.support == .verified
                    ? Hardware(model: "Mac0,0", chip: host.chip) : host)
                defer { sensor.close() }
                SensorService.serve { sensor.read() }
                return
            }
            if runSamplingFixture(argument) { return }
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        runSensorTests()
        runHardwareTests()
        try runDiagnosticTests()
        try runHistoryTests()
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
            // Use the production transport and require two consecutive complete replies.
            var rounds = 0
            var complete = 0
            let probe = Sampling(argument: { "--experimental-worker" }) { reading in
                rounds += 1
                complete = reading.passedValidation ? complete + 1 : 0
                let report = reading.diagnostic
                let keys = report?.accepted ?? [:]
                print("实验采样", rounds, report?.status ?? "无响应", "发现", report?.temperatureKeys.count ?? 0,
                      "CPU", keys["cpu"]?.count ?? 0, "GPU", keys["gpu"]?.count ?? 0,
                      "电池", keys["battery"]?.count ?? 0)
            }
            probe.resume()
            let deadline = ProcessInfo.processInfo.systemUptime + 15
            while rounds < 6 && ProcessInfo.processInfo.systemUptime < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            }
            probe.suspend()
            if rounds < 6 || complete < 2 { print("采样未完成或测点不全，请检查上方各组结果"); exit(3) }
        }
        if CommandLine.arguments.contains("--live") {
            let test = LiveTest()
            app.delegate = test
            withExtendedLifetime(test) { app.run() }
        }
    }
}
