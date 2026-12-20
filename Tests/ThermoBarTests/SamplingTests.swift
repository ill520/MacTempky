import Foundation

private final class Probe: TemperatureReader {
    var index = 0
    func read() -> Reading {
        index += 1
        if index == 1 { Thread.sleep(forTimeInterval: 0.18) }
        return Reading(peak: Double(index), source: nil, cpuAverage: nil, cpuMax: nil,
                       gpuAverage: nil, battery: nil)
    }
    func close() {}
}

@MainActor
func runSamplingTests() {
    var results: [Reading] = []
    let sampling = Sampling(sensor: Probe(), interval: 0.05) { results.append($0) }
    sampling.resume()
    sampling.resume()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
    sampling.suspend()
    precondition(results.contains(.missing) && results.contains { $0.peak == 2 })
    precondition(!results.contains { $0.peak == 1 })
    let count = results.count
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
    precondition(results.count == count)
    sampling.resume()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
    sampling.suspend()
    precondition(results.count > count)
}
