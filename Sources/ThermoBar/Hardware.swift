import Foundation
import Darwin

enum Support: String, Codable, Sendable {
    case verified, experimental, unsupported
}

struct Hardware: Sendable, Equatable {
    let model: String
    let chip: String
    let support: Support

    init(model: String, chip: String) {
        // Only permit Apple's model identifier shape. Never include arbitrary host strings.
        self.model = model.range(of: #"^(iMac|Mac(BookAir|BookPro|mini|Pro|Book)?)[0-9]{1,3},[0-9]{1,3}\z"#,
                                 options: .regularExpression) != nil ? model : "unknown"
        let silicon = chip.range(of: #"^Apple M[1-5]( Pro| Max| Ultra)?\z"#,
                                 options: .regularExpression) != nil
        self.chip = silicon ? chip : "unsupported"
        if !silicon || self.model == "unknown" {
            support = .unsupported
        } else if model == "Mac15,12" && chip == "Apple M3" {
            support = .verified
        } else {
            support = .experimental
        }
    }

    static let current = Hardware(model: query("hw.model"), chip: query("machdep.cpu.brand_string"))

    private static func query(_ name: String) -> String {
        var buffer = [UInt8](repeating: 0, count: 128)
        var count = buffer.count
        guard sysctlbyname(name, &buffer, &count, nil, 0) == 0 else { return "" }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }
}

struct Channels {
    var cpu: [String] = []
    var gpu: [String] = []
    var battery: [String] = []
    var other: [String] = []
    var keys: [String] { cpu + gpu + battery + other }

    static let verified = Channels(cpu: Sensor.cpu, gpu: Sensor.gpu, battery: Sensor.battery, other: Sensor.other)

    static func validName(_ key: String) -> Bool {
        key.utf8.count == 4 && key.first == "T" && key.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }
    }

    static func candidates(_ keys: [String]) -> Channels {
        var groups = Channels()
        for key in Set(keys).sorted() where validName(key) {
            switch key.prefix(2) {
            case "Te", "Tp": groups.cpu.append(key)
            case "Tg": groups.gpu.append(key)
            case "TB" where Sensor.battery.contains(key): groups.battery.append(key)
            default: continue
            }
        }
        return groups
    }
}

// Experimental groups need multiple changing channels with plausible readings.
// Never promote an experimental profile to verified on the basis of a successful scan.
struct Qualification {
    private struct Evidence {
        var first: Double
        var count = 0
        var changed = false
        var accepted = false
    }
    private var history: [String: Evidence] = [:]

    mutating func select(_ groups: Channels, values: [String: Double], reference: Double?) -> Channels {
        func corroborated(_ keys: [String]) -> [String] {
            var eligible: [String] = []
            for key in keys {
                guard let v = values[key], v.isFinite, (5...160).contains(v) else {
                    history[key] = nil
                    continue
                }
                var e = history[key] ?? Evidence(first: v)
                e.count = min(3, e.count + 1)
                if abs(e.first - v) >= 0.05 { e.changed = true }
                history[key] = e
                if e.count == 3 && e.changed { eligible.append(key) }
            }
            let sorted = eligible.sorted { values[$0]! < values[$1]! }
            for (a, b) in zip(sorted, sorted.dropFirst()) where values[b]! - values[a]! <= 25 {
                history[a]?.accepted = true
                history[b]?.accepted = true
            }
            // Once qualified, do not hide an isolated hot spot or average it away.
            return eligible.filter { history[$0]?.accepted == true }
        }
        let cells = groups.battery.filter { key in
            guard let v = values[key], (1...85).contains(v) else {
                history[key] = nil
                return false
            }
            if let reference {
                history[key] = nil
                return (1...85).contains(reference) && abs(v - reference) <= 3
            }
            // Some Macs omit the registry reference. Require two agreeing battery keys
            // across three consecutive samples; a lone reading cannot qualify.
            guard groups.battery.contains(where: { other in
                guard other != key, let peer = values[other], (1...85).contains(peer) else { return false }
                return abs(v - peer) <= 3
            }) else {
                history[key] = nil
                return false
            }
            var e = history[key] ?? Evidence(first: v)
            e.count = min(3, e.count + 1)
            history[key] = e
            return e.count == 3
        }
        return Channels(cpu: corroborated(groups.cpu), gpu: corroborated(groups.gpu), battery: cells)
    }
}
