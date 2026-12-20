import Foundation
import Darwin

// The helper is this same executable. It never opens a window or writes readings to disk.
enum SensorService {
    static let argument = "--sensor-worker"
    static let maxReply = 64 * 1024

    static func run() {
        let sensor = Sensor()
        defer { sensor.close() }
        serve { sensor.read() }
    }

    static func serve(_ read: () -> Reading) {
        let encoder = JSONEncoder()
        while readLine() == "sample" {
            do {
                var data = try encoder.encode(read())
                guard data.count < maxReply else { return }
                data.append(10)
                try FileHandle.standardOutput.write(contentsOf: data)
            } catch { return } // Parent exited or pipe failed.
        }
    }

    static func receive(from handle: FileHandle) -> Reading? {
        var data = Data()
        // FileHandle.read(upToCount:) can wait for the whole buffer on a live pipe.
        // A POSIX read returns as soon as the first bytes are available.
        var bytes = [UInt8](repeating: 0, count: 4096)
        while data.count < maxReply {
            let count = bytes.withUnsafeMutableBytes {
                Darwin.read(handle.fileDescriptor, $0.baseAddress, min($0.count, maxReply - data.count))
            }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { return nil }
            data.append(contentsOf: bytes.prefix(count))
            if data.last == 10 {
                guard let reply = try? JSONDecoder().decode(Reading.self, from: data),
                      reply.diagnostic?.schema == 1,
                      reply.peak == nil || reply.cpuMax != nil || reply.gpuAverage != nil else { return nil }
                return reply
            }
        }
        return nil
    }
}

@MainActor
private final class SensorWorker {
    let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    init(argument: String) throws {
        guard let url = Bundle.main.executableURL else { throw CocoaError(.fileNoSuchFile) }
        process.executableURL = url
        process.arguments = [argument]
        process.standardInput = input
        process.standardOutput = output
        process.qualityOfService = .utility
        // A failed write after a helper crash must not kill the UI with SIGPIPE.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        try process.run()
    }

    func request(_ complete: @escaping @MainActor @Sendable (Reading?) -> Void) throws {
        // Only one small request may be outstanding. Read the reply off the UI thread.
        try input.fileHandleForWriting.write(contentsOf: Data("sample\n".utf8))
        let handle = output.fileHandleForReading
        DispatchQueue.global(qos: .utility).async {
            let reply = SensorService.receive(from: handle)
            DispatchQueue.main.async { complete(reply) }
        }
    }

    func stop() {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}

@MainActor
final class Sampling {
    private var worker: SensorWorker?
    private var retiring: [Process] = []
    private let deliver: (Reading) -> Void
    private var timer: DispatchSourceTimer?
    private var started: TimeInterval?
    private var retryAfter = 0.0
    private var failures = 0
    private let interval: TimeInterval
    private let timeout: TimeInterval
    private let argument: () -> String

    init(interval: TimeInterval = 1, timeout: TimeInterval = 2,
         argument: @escaping () -> String = { SensorService.argument },
         deliver: @escaping (Reading) -> Void) {
        self.interval = interval
        self.timeout = timeout
        self.argument = argument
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
            if now - started >= timeout { fail(.timeout) }
            return
        }
        guard now >= retryAfter else { return }
        do {
            if worker == nil {
                retiring.removeAll { !$0.isRunning }
                // Bound resources even if a kernel call prevents a process from exiting.
                guard retiring.count < 2 else { fail(.timeout); return }
                worker = try SensorWorker(argument: argument())
            }
            guard let worker, worker.process.isRunning else { fail(.unavailable); return }
            // Time the request itself, not process creation on a cold or busy host.
            let requestedAt = ProcessInfo.processInfo.systemUptime
            started = requestedAt
            try worker.request { [weak self, weak worker] reply in
                guard let self, let worker, self.worker === worker, self.timer != nil else { return }
                self.started = nil
                guard ProcessInfo.processInfo.systemUptime - requestedAt < self.timeout else {
                    self.fail(.timeout)
                    return
                }
                guard let reply else { self.fail(.unavailable); return }
                self.failures = 0
                self.deliver(reply)
            }
        } catch { fail(.unavailable) }
    }

    private func retire() {
        started = nil
        guard let worker else { return }
        self.worker = nil
        worker.stop()
        if worker.process.isRunning { retiring.append(worker.process) }
    }

    private func fail(_ state: Diagnostic.State) {
        retire()
        failures = min(failures + 1, 6)
        let delay = min(30, interval * Double(1 << (failures - 1)))
        retryAfter = ProcessInfo.processInfo.systemUptime + delay
        var reading = Reading.missing
        reading.diagnostic = Diagnostic(.current, state: state)
        deliver(reading)
    }

    func suspend() {
        timer?.cancel()
        timer = nil
        retire()
        retryAfter = 0
        failures = 0
    }
}
