import Darwin
import Foundation

private enum Fixture: String {
    case normal, blocked, malformed, emptyObject, orphanPeak, oversized, crash
    var argument: String { "--fixture-" + rawValue }
}

private func sample(_ peak: Double) -> Reading {
    Reading(peak: peak, source: "CPU", cpuAverage: peak, cpuMax: peak,
            gpuAverage: peak - 1, battery: nil, diagnostic: Diagnostic(.current, state: .ready))
}

// Only the test executable handles these arguments, before creating NSApplication.
func runSamplingFixture(_ argument: String) -> Bool {
    let prefix = "--fixture-"
    guard argument.hasPrefix(prefix) else { return false }
    guard let fixture = Fixture(rawValue: String(argument.dropFirst(prefix.count))) else { exit(2) }
    switch fixture {
    case .normal:
        var peak = 40.0
        SensorService.serve {
            peak += 1
            return sample(peak)
        }
    case .blocked:
        // Simulate a read that outlives termination and sends an obsolete value.
        signal(SIGTERM, SIG_IGN)
        var first = true
        SensorService.serve {
            if first { first = false; return sample(70) }
            Thread.sleep(forTimeInterval: 1.5)
            return sample(99)
        }
    case .orphanPeak:
        SensorService.serve {
            Reading(peak: 60, source: nil, cpuAverage: nil, cpuMax: nil, gpuAverage: nil,
                    battery: nil, diagnostic: Diagnostic(.current, state: .ready))
        }
    case .malformed, .emptyObject, .oversized, .crash:
        guard readLine() == "sample" else { exit(3) }
        if fixture == .crash { exit(4) }
        let body = fixture == .malformed ? "bad json\n" : "{}\n"
        let data = fixture == .oversized ? Data(repeating: 65, count: SensorService.maxReply)
            : Data(body.utf8)
        FileHandle.standardOutput.write(data)
        // Keep the pipe open. The parent must reject the reply without waiting for EOF.
        _ = readLine()
    }
    return true
}

@MainActor
private func waitForSamples(_ condition: () -> Bool) {
    let deadline = ProcessInfo.processInfo.systemUptime + 5
    while !condition() {
        precondition(ProcessInfo.processInfo.systemUptime < deadline, "等待采样回调超时")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }
}

@MainActor
private func checkRecovery(_ fault: Fixture) {
    var launches = 0
    var results: [Reading] = []
    let sampling = Sampling(interval: 0.05, timeout: 1, argument: {
        launches += 1
        return (launches == 1 ? fault : Fixture.normal).argument
    }) { results.append($0) }
    sampling.resume()
    let failure = fault == .blocked ? 1 : 0
    waitForSamples { results.count >= failure + 4 }
    if fault == .blocked {
        precondition(results.first == sample(70))
        // Keep accepting fresh replies past the delayed worker's return.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.8))
    }
    sampling.suspend()
    precondition(launches == 2, fault.argument)
    var missing = Reading.missing
    missing.diagnostic = Diagnostic(.current, state: fault == .blocked ? .timeout : .unavailable)
    precondition(results[failure] == missing, fault.argument)
    for (index, reading) in results.dropFirst(failure + 1).enumerated() {
        precondition(reading == sample(41 + Double(index)), fault.argument)
    }
}

@MainActor
func runSamplingTests() {
    for fault in [Fixture.blocked, .malformed, .emptyObject, .orphanPeak, .oversized, .crash] {
        checkRecovery(fault)
    }

    var launches = 0
    var results: [Reading] = []
    let sampling = Sampling(interval: 0.05, timeout: 1, argument: {
        launches += 1
        return (launches == 1 ? Fixture.blocked : .normal).argument
    }) { results.append($0) }
    // Pause during the second read and stay paused through its late reply.
    sampling.resume()
    waitForSamples { !results.isEmpty }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
    sampling.suspend()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.6))
    precondition(results == [sample(70)])

    for cycle in 2...4 {
        results.removeAll()
        sampling.resume()
        sampling.resume()
        waitForSamples { results.count >= 3 }
        sampling.suspend()
        sampling.suspend()
        precondition(launches == cycle, "恢复轮次 \(cycle)，启动 \(launches) 次，状态 \(results.compactMap { $0.diagnostic?.state.rawValue })")
        precondition(results.prefix(3) == [sample(41), sample(42), sample(43)])
        let count = results.count
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        precondition(results.count == count)
    }
}
