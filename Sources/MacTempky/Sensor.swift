import Darwin
import IOKit
import Foundation

/// 仅由独立采样进程串行调用。连接期间只缓存通道信息，不缓存温度。
final class Sensor {
    private var connection: io_connect_t = 0
    private var readable: [String] = []
    private var formats: [String: TemperatureFormat] = [:]

    enum TemperatureFormat: UInt32 {
        case float = 0x666c7420 // flt
        case fixed = 0x73703738 // sp78

        var size: UInt32 { self == .float ? 4 : 2 }

        init?(type: UInt32, bytes: UInt32) {
            guard let format = Self(rawValue: type), bytes == format.size else { return nil }
            self = format
        }

        func decode(_ word: UInt32) -> Double? {
            switch self {
            case .float:
                let value = Float(bitPattern: word)
                return value.isFinite ? Double(value) : nil
            case .fixed:
                // First two bytes in wire order, 8 fractional bits.
                let raw = UInt16(bigEndian: UInt16(truncatingIfNeeded: word))
                return Double(Int16(bitPattern: raw)) / 256
            }
        }
    }
    let hardware: Hardware
    private(set) var inventory: [String] = []
    private(set) var active = Channels()
    private var candidates = Channels()
    private var validation = ChannelValidation()
    private var batteryExpected = false
    private var retry: Retry?
    private var input = [UInt32](repeating: 0, count: 20)
    private var output = [UInt32](repeating: 0, count: 20)

    init(hardware: Hardware = .current) { self.hardware = hardware }

    deinit { close() }

    private func disconnect() {
        if connection != 0 { IOServiceClose(connection) }
        connection = 0
    }

    func close() {
        disconnect()
        readable.removeAll()
        formats.removeAll()
        inventory.removeAll()
        active = Channels()
        candidates = Channels()
        validation = ChannelValidation()
        batteryExpected = false
        retry = nil
    }

    // 校验超时当轮仍可展示独立通过的电池值。退避期间只返回诊断，不重放旧温度。
    struct Retry {
        let diagnostic: Diagnostic
        let started: TimeInterval

        func pending(at now: TimeInterval) -> Reading? {
            guard now < started + 10 else { return nil }
            var result = Reading.missing
            result.diagnostic = diagnostic
            return result
        }
    }

    func read() -> Reading {
        guard hardware.support != .unsupported else {
            var reading = Reading.missing
            reading.diagnostic = Diagnostic(hardware, state: .unsupported)
            return reading
        }
        if let pending = retry?.pending(at: ProcessInfo.processInfo.systemUptime) { return pending }
        retry = nil
        if connection == 0, !open() { return failed(connection == 0 ? .unavailable : .noChannels) }

        let start = ContinuousClock.now
        var values: [String: Double] = [:]
        values.reserveCapacity(readable.count)
        for key in readable {
            if let format = formats[key], let data = request(.value, key, bytes: format.size) {
                values[key] = format.decode(data[12])
            }
            // 唤醒或阻塞时丢弃跨越一个采样周期的整批数据。
            if connection == 0 || start.duration(to: .now) >= .seconds(1) {
                return failed()
            }
        }
        let reference = candidates.battery.isEmpty ? nil : Self.batteryReference()
        guard start.duration(to: .now) < .seconds(1) else { return failed() }
        let result = validation.evaluate(hardware, candidates: candidates, inventory: inventory,
                                         values: values, reference: reference, batteryExpected: batteryExpected)
        active = validation.active
        if let diagnostic = result.diagnostic,
           diagnostic.state == .validationTimeout || diagnostic.state == .unavailable {
            scheduleRetry(diagnostic)
        }
        return result
    }

    private func failed(_ state: Diagnostic.State = .unavailable) -> Reading {
        let diagnostic = Diagnostic(hardware, state: state, inventory: inventory)
        scheduleRetry(diagnostic)
        var result = Reading.missing
        result.diagnostic = diagnostic
        return result
    }

    private func scheduleRetry(_ diagnostic: Diagnostic) {
        close()
        retry = Retry(diagnostic: diagnostic, started: ProcessInfo.processInfo.systemUptime)
    }

    static func expectsBattery(_ hardware: Hardware) -> Bool {
        if hardware.support == .verified || hardware.model.contains("Book") { return true }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return false }
        IOObjectRelease(service)
        return true
    }

    private static func batteryReference() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let raw = IORegistryEntryCreateCFProperty(service, "Temperature" as CFString,
                kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber else { return nil }
        return raw.doubleValue / 100
    }

    // 仅采用 Mac15,12 本机多轮核对过的键，不把其他机型的同前缀键自动归类。
    // 一个键只计一次。不同键可能是同一测点的不同校准值，均温按通道计算。
    static let cpu = [
        "Tp00", "Tp01", "Tp02", "Tp04", "Tp05", "Tp06", "Tp08", "Tp09", "Tp0A",
        "Tp0C", "Tp0D", "Tp0E", "Tp0G", "Tp0H", "Tp0I", "Tp0K", "Tp0L", "Tp0M",
        "Tp0O", "Tp0P", "Tp0Q", "Tp0S", "Tp0T", "Tp0U", "Tp0W", "Tp0X", "Tp0Y",
        "Tp0a", "Tp0b", "Tp0c", "Tp0e", "Tp0f", "Tp0g", "Tp0i", "Tp0j", "Tp0k",
        "Tp0m", "Tp0n", "Tp0o", "Tp0q", "Tp0r", "Tp0s", "Tp0u", "Tp0v", "Tp0w",
        "Tp0y", "Tp0z", "Tp10", "Tp12", "Tp13", "Tp14", "Tp16", "Tp17", "Tp18",
        "Tp1E", "Tp1F", "Tp1H", "Tp1I", "Tp1K", "Tp1L",
        "Te04", "Te05", "Te06", "Te0K", "Te0L", "Te0M", "Te0O", "Te0P"
    ]
    static let gpu = [
        "Tg0C", "Tg0D", "Tg0O", "Tg0P", "Tg0W", "Tg0X",
        "Tg0a", "Tg0b", "Tg0i", "Tg0j", "Tg0u", "Tg0v"
    ]
    static let battery = ["TB0T", "TB1T", "TB2T"]
    // 温度随采样变化、具体部件未确认的温度键，只用原键名标示来源。
    static let other = [
        "T5SP", "TCHP", "TCMb", "TCMz", "TDBP", "TDeL", "TH0T", "TH0x", "TIOP", "TMVR",
        "TPD0", "TPD1", "TPD2", "TPD3", "TPD4", "TPD5", "TPD6", "TPD7", "TPDX", "TPMP", "TPSP",
        "TRD0", "TRD1", "TRD2", "TRD3", "TRD4", "TRD5", "TRD6", "TRD7", "TRDX", "TSCD",
        "TVA0", "TVD0", "TVS0", "TVS1", "TVSx", "TVs1", "TW0P",
        "Th00", "Th01", "Th02", "Th08", "Th09", "Th0A", "Tm0B",
        "Ts0G", "Ts0H", "Ts0I", "Ts0K", "Ts0L", "Ts0M", "Ts0P",
        "Ts0S", "Ts0T", "Ts0U", "Ts0W", "Ts0X", "Ts1P"
    ]

    static let componentRange: ClosedRange<Double> = 5...160
    static let batteryRange: ClosedRange<Double> = 1...85

    static func summarize(_ values: [String: Double], groups: Channels = .verified) -> Reading {
        var peak: Double?
        var source: String?
        func group(_ keys: [String], _ label: String?, battery: Bool = false) -> (average: Double?, max: Double?) {
            var sum = 0.0
            var count = 0
            var highest = -Double.infinity
            for key in keys {
                // 本机可见零值占位。异常值丢弃，130°C 仅是绘制量程。
                guard let value = values[key], (battery ? batteryRange : componentRange).contains(value) else { continue }
                sum += value
                count += 1
                highest = max(highest, value)
                if value > (peak ?? -.infinity) {
                    peak = value
                    source = label ?? key
                }
            }
            return count == 0 ? (nil, nil) : (sum / Double(count), highest)
        }
        let processor = group(groups.cpu, "CPU")
        let graphics = group(groups.gpu, "GPU")
        let cells = group(groups.battery, "电池", battery: true)
        _ = group(groups.other, nil)
        // CPU、GPU 都缺测时，仅在详情中展示电池，避免把它当作全机峰值。
        if processor.max == nil && graphics.max == nil { peak = nil; source = nil }
        return Reading(peak: peak, source: source, cpuAverage: processor.average,
                       cpuMax: processor.max, gpuAverage: graphics.average, battery: cells.max)
    }

    private func open() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var port: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &port) == KERN_SUCCESS else { return false }
        connection = port
        let known = hardware.support == .verified
        let keys = known ? Channels.verified.keys : discover()
        guard connection != 0 else { return false }
        for key in keys {
            if let info = request(.metadata, key),
               let format = TemperatureFormat(type: info[8], bytes: info[7]),
               !known || format == .float {
                formats[key] = format
                inventory.append(key)
            }
            if connection == 0 { return false }
        }
        let found = Set(inventory)
        if known {
            candidates = Channels(cpu: Self.cpu.filter(found.contains), gpu: Self.gpu.filter(found.contains),
                                  battery: Self.battery.filter(found.contains), other: Self.other.filter(found.contains))
        } else {
            candidates = Channels.candidates(inventory, intel: hardware.chip == "Intel")
        }
        readable = candidates.keys
        batteryExpected = Self.expectsBattery(hardware)
        return !readable.isEmpty
    }

    private func discover() -> [String] {
        guard let info = request(.value, "#KEY") else { return [] }
        let count = Int(info[12].bigEndian)
        guard (1...8192).contains(count) else { return [] }
        var names = Set<String>()
        for index in 0..<count {
            guard let item = request(.index, "", index: UInt32(index)) else {
                if connection == 0 { return [] }
                continue
            }
            guard item[0] >> 24 == 84 else { continue } // T
            let name = withUnsafeBytes(of: item[0].bigEndian) { String(decoding: $0, as: UTF8.self) }
            if Channels.validName(name) { names.insert(name) }
            guard names.count <= 1024 else { return [] }
        }
        return names.sorted()
    }

    private static func code(_ key: String) -> UInt32 {
        key.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private enum Query: UInt32 {
        case value = 5
        case index = 8
        case metadata = 9
    }

    // AppleSMC 非公开协议，本机实测 selector 2、80 字节、小端字序。
    // 仅枚举键名、取元数据或读值。按 32 位字定位，避免依赖 Swift 结构体填充。
    private func request(_ query: Query, _ key: String, index: UInt32 = 0, bytes: UInt32 = 4) -> [UInt32]? {
        input[0] = Self.code(key)
        input[7] = query == .value ? bytes : 0
        input[10] = query.rawValue << 16  // 字节 42
        input[11] = index
        var size = 80
        let status = IOConnectCallStructMethod(connection, 2, input, 80, &output, &size)
        guard status == KERN_SUCCESS, size == 80 else {
            // 先保留已发现的键，供调用者生成故障诊断，再由其清空采样状态。
            disconnect()
            return nil
        }
        guard output[10] & 0xffff == 0 else { return nil }  // 字节 40、41
        return output
    }
}
