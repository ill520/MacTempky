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
        self.model = model.range(of: #"^(iMac(Pro)?|Mac(BookAir|BookPro|mini|Pro|Book)?)[0-9]{1,3},[0-9]{1,3}\z"#,
                                 options: .regularExpression) != nil ? model : "unknown"
        let silicon = chip.range(of: #"^Apple M[1-5]( Pro| Max| Ultra)?\z"#,
                                 options: .regularExpression) != nil
        // Never put arbitrary processor brand strings in diagnostics.
        let intel = chip.hasPrefix("Intel(R) Core(TM) ") || chip.hasPrefix("Intel(R) Xeon(R) ")
        self.chip = silicon ? chip : (intel ? "Intel" : "unsupported")
        if !(silicon || intel) || self.model == "unknown" {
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

    static func candidates(_ keys: [String], intel: Bool = false) -> Channels {
        var groups = Channels()
        for key in Set(keys).sorted() where validName(key) {
            if intel {
                // Narrow hypotheses only. Do not classify all TC/TG enclosure sensors.
                if key.range(of: #"^TC([0-9]C|0[DP]|XC)$"#, options: .regularExpression) != nil {
                    groups.cpu.append(key)
                } else if ["TG0D", "TG0P", "TG1D", "TG1P"].contains(key) {
                    groups.gpu.append(key)
                } else if Sensor.battery.contains(key) {
                    groups.battery.append(key)
                }
                continue
            }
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
    private var batteryPairs: [Set<String>: Int] = [:]

    private mutating func selectBattery(_ keys: [String], values: [String: Double],
                                        reference: Double?) -> [String] {
        let cells = keys.compactMap { key -> (key: String, value: Double)? in
            guard let value = values[key], Sensor.batteryRange.contains(value) else { return nil }
            return (key, value)
        }
        if let reference, Sensor.batteryRange.contains(reference) {
            batteryPairs.removeAll()
            return cells.filter { abs($0.value - reference) <= 3 }.map(\.key)
        }

        // 无有效系统参考时，同一对电池键需连续三轮一致。缺测、越界或更换搭档均重新计数。
        var current: [Set<String>: Int] = [:]
        var accepted = Set<String>()
        for (index, cell) in cells.enumerated() {
            for peer in cells.dropFirst(index + 1) where peer.key != cell.key && abs(cell.value - peer.value) <= 3 {
                let pair: Set = [cell.key, peer.key]
                let count = min(3, batteryPairs[pair, default: 0] + 1)
                current[pair] = count
                if count == 3 { accepted.formUnion(pair) }
            }
        }
        batteryPairs = current
        return cells.map(\.key).filter(accepted.contains)
    }

    mutating func select(_ groups: Channels, values: [String: Double], reference: Double?,
                         verified: Bool = false) -> Channels {
        func valid(_ key: String) -> Bool {
            values[key].map(Sensor.componentRange.contains) == true
        }
        func corroborated(_ keys: [String]) -> [String] {
            var eligible: [String] = []
            for key in keys {
                guard let v = values[key], Sensor.componentRange.contains(v) else {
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
        let cells = selectBattery(groups.battery, values: values, reference: reference)
        if verified {
            return Channels(cpu: groups.cpu.filter(valid), gpu: groups.gpu.filter(valid),
                            battery: cells, other: groups.other.filter(valid))
        }
        return Channels(cpu: corroborated(groups.cpu), gpu: corroborated(groups.gpu), battery: cells)
    }
}

struct ChannelValidation {
    private var evidence = Qualification()
    private var emptyBatches = 0
    private var withoutProcessor = 0
    private(set) var active = Channels()

    mutating func evaluate(_ hardware: Hardware, candidates: Channels, inventory: [String],
                           values: [String: Double], reference: Double?, batteryExpected: Bool) -> Reading {
        active = evidence.select(candidates, values: values, reference: reference,
                                 verified: hardware.support == .verified)
        var result = Sensor.summarize(values, groups: active)
        emptyBatches = values.isEmpty ? emptyBatches + 1 : 0
        withoutProcessor = result.peak == nil ? withoutProcessor + 1 : 0
        let state: Diagnostic.State
        if emptyBatches >= 3 {
            state = .unavailable
        } else if withoutProcessor >= 12 {
            state = .validationTimeout
        } else if result.peak == nil && result.battery == nil {
            state = .checking
        } else if !result.hasProcessorReadings || (batteryExpected && result.battery == nil) {
            state = .partial
        } else {
            state = .ready
        }
        result.diagnostic = Diagnostic(hardware, state: state, inventory: inventory, active: active)
        return result
    }
}
