import Foundation

protocol TemperatureReader: AnyObject {
    func read() -> Reading
    func close()
}

extension Sensor: TemperatureReader {}

// Confine the non-thread-safe reader (including close and reconnect) to one queue.
private final class SensorWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "MacTempky.sensors", qos: .utility)
    private let reader: TemperatureReader

    init(_ reader: TemperatureReader) { self.reader = reader }

    func read(_ complete: @escaping @Sendable (Reading) -> Void) {
        queue.async { complete(self.reader.read()) }
    }

    func close() {
        queue.async { self.reader.close() }
    }
}

// Only the serial worker touches IOKit. The main queue owns the timer and freshness checks.
@MainActor
final class Sampling {
    private let worker: SensorWorker
    private let deliver: (Reading) -> Void
    private var timer: DispatchSourceTimer?
    private var generation = 0
    private var started: TimeInterval?
    private let interval: TimeInterval

    init(sensor: TemperatureReader, interval: TimeInterval = 1,
         deliver: @escaping (Reading) -> Void) {
        worker = SensorWorker(sensor)
        self.interval = interval
        self.deliver = deliver
    }

    func resume() {
        guard timer == nil else { return }
        let clock = DispatchSource.makeTimerSource(queue: .main)
        clock.schedule(deadline: .now(), repeating: interval, leeway: .milliseconds(15))
        clock.setEventHandler { [weak self] in self?.tick() }
        timer = clock
        clock.activate()
    }

    private func tick() {
        guard timer != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let started {
            // Don't queue a second request behind a slow driver, or show an old peak forever.
            if now - started >= 2 * interval { deliver(.missing) }
            return
        }
        started = now
        let current = generation
        worker.read { [weak self] value in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == current else { return }
                self.started = nil
                let duration = ProcessInfo.processInfo.systemUptime - now
                self.deliver(duration < 2 * self.interval ? value : .missing)
            }
        }
    }

    func suspend() {
        guard let timer else { return }
        timer.cancel()
        self.timer = nil
        generation += 1
        started = nil
        worker.close()
    }
}
