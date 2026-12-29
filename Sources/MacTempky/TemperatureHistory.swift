import Foundation
import SQLite3

struct TemperaturePoint: Sendable, Equatable {
    let time: TimeInterval
    let degrees: Double
    let startsRun: Bool
    var followsSleep = false
}

struct TemperatureSeries {
    static let day: TimeInterval = 86_400
    private(set) var points: ArraySlice<TemperaturePoint>
    private var interrupted = true

    init(restoring samples: [TemperaturePoint] = []) {
        points = samples[...]
    }

    mutating func trim(at now: TimeInterval) {
        while let first = points.first, first.time <= now - Self.day { points.removeFirst() }
        if let first = points.first, !first.startsRun {
            points[points.startIndex] = TemperaturePoint(time: first.time, degrees: first.degrees, startsRun: true)
        }
        while let last = points.last, last.time > now {
            points.removeLast()
            interrupted = true
        }
        if points.startIndex > 4096 { points = Array(points)[...] }
    }

    mutating func record(_ degrees: Double?, at now: TimeInterval, afterSleep: Bool = false) -> TemperaturePoint? {
        trim(at: now)
        guard let degrees, Sensor.componentRange.contains(degrees) else {
            interrupted = true
            return nil
        }
        let gap = points.last.map { now - $0.time } ?? .infinity
        let point = TemperaturePoint(time: now, degrees: degrees, startsRun: interrupted || gap > 3 || afterSleep,
                                     followsSleep: afterSleep && !points.isEmpty)
        if gap == 0 { return nil }
        points.append(point)
        interrupted = false
        return point
    }
}

// Owned exclusively by the recorder's serial queue. Only timestamp, peak and continuity are stored.
final class HistoryDatabase {
    private let db: OpaquePointer
    enum Failure: Error { case database }

    init(file: URL) throws {
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        // SQLite NOFOLLOW also checks system aliases in the directory path.
        // Resolve the existing directory only, never a link at the database filename.
        guard let canonical = realpath(folder.path, nil) else { throw Failure.database }
        defer { free(canonical) }
        let path = URL(fileURLWithPath: String(cString: canonical)).appendingPathComponent(file.lastPathComponent).path
        var connection: OpaquePointer?
        let status = sqlite3_open_v2(path, &connection,
                                     SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW, nil)
        guard status == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw Failure.database
        }
        db = connection
        sqlite3_busy_timeout(db, 250)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        try execute("PRAGMA secure_delete = ON")
        try execute("CREATE TABLE IF NOT EXISTS samples(t REAL PRIMARY KEY, value REAL NOT NULL, gap INTEGER NOT NULL) WITHOUT ROWID")
    }

    deinit { sqlite3_close(db) }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.database }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var query: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK, let query else {
            throw Failure.database
        }
        return query
    }

    func save(_ points: [TemperaturePoint], at now: TimeInterval) throws {
        let cutoff = now - TemperatureSeries.day
        try execute("BEGIN IMMEDIATE")
        do {
            // Two range queries let SQLite use the timestamp index without scanning an entire day.
            for (sql, boundary) in [("DELETE FROM samples WHERE t <= ?", cutoff),
                                    ("DELETE FROM samples WHERE t > ?", now)] {
                let query = try prepare(sql)
                defer { sqlite3_finalize(query) }
                sqlite3_bind_double(query, 1, boundary)
                guard sqlite3_step(query) == SQLITE_DONE else { throw Failure.database }
            }
            let insert = try prepare("INSERT OR REPLACE INTO samples VALUES (?, ?, ?)")
            defer { sqlite3_finalize(insert) }
            for point in points where point.time > cutoff && point.time <= now {
                sqlite3_bind_double(insert, 1, point.time)
                sqlite3_bind_double(insert, 2, point.degrees)
                // Older readers already treat every nonzero value as a break.
                sqlite3_bind_int(insert, 3, point.followsSleep ? 2 : (point.startsRun ? 1 : 0))
                guard sqlite3_step(insert) == SQLITE_DONE else { throw Failure.database }
                sqlite3_reset(insert)
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func load(at now: TimeInterval) throws -> [TemperaturePoint] {
        try save([], at: now)
        let query = try prepare("SELECT t, value, gap FROM samples ORDER BY t")
        defer { sqlite3_finalize(query) }
        var result: [TemperaturePoint] = []
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { return result }
            guard status == SQLITE_ROW, result.count < 100_000 else { throw Failure.database }
            let time = sqlite3_column_double(query, 0)
            let value = sqlite3_column_double(query, 1)
            guard time > now - TemperatureSeries.day, time <= now,
                  Sensor.componentRange.contains(value) else { continue }
            let gap = result.last.map { time - $0.time > 3 } ?? true
            let reason = sqlite3_column_int(query, 2)
            result.append(TemperaturePoint(time: time, degrees: value, startsRun: gap || reason != 0,
                                           followsSleep: reason == 2 && !result.isEmpty))
        }
    }
}

// All mutable state below is confined to queue. Reading the disk never blocks hover or sampling.
final class TemperatureHistory: @unchecked Sendable {
    private let queue = DispatchQueue(label: "MacTempky.history", qos: .utility)
    private var database: HistoryDatabase?
    private var series = TemperatureSeries()
    private var pending: [TemperaturePoint] = []
    private var lastSave = 0.0
    private var storageFailed = false
    private var wakeTime: TimeInterval?
    // One reference per minute, in memory only. Never write battery readings or estimates to SQLite.
    private var batterySamples: [(time: TimeInterval, value: Double)] = []

    static var localFile: URL? {
        #if MACTEMPKY_TESTS
        return nil
        #else
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("MacTempky/History", isDirectory: true)
            .appendingPathComponent("temperatures.sqlite")
        #endif
    }

    init(file: URL? = TemperatureHistory.localFile, now: TimeInterval = Date().timeIntervalSince1970) {
        guard let file else { return }
        queue.async { [self] in
            do {
                let database = try HistoryDatabase(file: file)
                series = TemperatureSeries(restoring: try database.load(at: now))
                self.database = database
                lastSave = now
            } catch { storageFailed = true }
        }
    }

    func didWake(at now: TimeInterval = Date().timeIntervalSince1970) {
        queue.async { [self] in wakeTime = now }
    }

    private func trimBattery(at now: TimeInterval) {
        while let first = batterySamples.first, first.time <= now - TemperatureSeries.day {
            batterySamples.removeFirst()
        }
        while let last = batterySamples.last, last.time > now { batterySamples.removeLast() }
    }

    func record(_ temperature: Double?, battery: Double? = nil, at now: TimeInterval = Date().timeIntervalSince1970) {
        queue.async { [self] in
            trimBattery(at: now)
            if let battery, Sensor.batteryRange.contains(battery),
               now - (batterySamples.last?.time ?? -.infinity) >= 60 {
                batterySamples.append((now, battery))
            }
            let woke = wakeTime.map { (0...15).contains(now - $0) } ?? false
            if let point = series.record(temperature, at: now, afterSleep: woke) {
                wakeTime = nil
                if database != nil { pending.append(point) }
            }
            if !woke { wakeTime = nil }
            if now < lastSave || now - lastSave >= 30 { save(at: now) }
        }
    }

    private func save(at now: TimeInterval) {
        guard let database else { return }
        do {
            try database.save(pending, at: now)
            pending.removeAll(keepingCapacity: true)
            storageFailed = false
        } catch {
            storageFailed = true
            pending.removeAll { $0.time <= now - TemperatureSeries.day || $0.time > now }
        }
        lastSave = now
    }

    func snapshot(at now: TimeInterval = Date().timeIntervalSince1970,
                  _ receive: @escaping @MainActor @Sendable (TemperaturePlot) -> Void) {
        queue.async { [self] in
            series.trim(at: now)
            trimBattery(at: now)
            let sorted = batterySamples.map(\.value).sorted()
            let median = sorted.isEmpty ? nil : (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
            let plot = TemperaturePlot(points: series.points, now: now, storageFailed: storageFailed,
                                       batteryMedian: median, batterySamples: batterySamples)
            DispatchQueue.main.async { receive(plot) }
        }
    }

    func flush(at now: TimeInterval = Date().timeIntervalSince1970) {
        queue.sync { save(at: now) }
    }
}
