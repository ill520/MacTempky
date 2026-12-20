func runHardwareTests() {
    checkIntelDiscovery()
    precondition(Hardware(model: "Mac15,12", chip: "Apple M3").support == .verified)
    for generation in 1...5 {
        for suffix in ["", " Pro", " Max", " Ultra"] {
            let h = Hardware(model: "Mac15,13", chip: "Apple M\(generation)\(suffix)")
            precondition(h.support == .experimental)
        }
    }
    precondition(Hardware(model: "MacBookAir10,1", chip: "Apple M1").support == .experimental)
    precondition(Hardware(model: "Macmini9,1", chip: "Apple M1").support == .experimental)
    precondition(Hardware(model: "iMac21,1", chip: "Apple M1").support == .experimental)
    precondition(Hardware(model: "Mac15,12", chip: "Intel").support == .unsupported)
    precondition(Hardware(model: "unknown", chip: "Apple M2").support == .unsupported)
    precondition(Hardware(model: "Mac15,12", chip: "Apple M10").support == .unsupported)
    let keys = Channels.candidates(["Tp00", "Tp00", "Te01", "Tg04", "Tg05", "TH0T", "TB0T", "Tg!x", "Tp0", "TgXYZ"])
    precondition(keys.keys.count == 5 && keys.other.isEmpty)
    var q = Qualification()
    var data = ["Tp00": 45.0, "Te01": 43, "Tg04": 40, "Tg05": 70, "TB0T": 36]
    for _ in 0..<4 {
        precondition(q.select(keys, values: data, reference: nil).keys.isEmpty)
    }
    data["Tp00"] = 50
    data["Te01"] = 51
    data["Tg05"] = 72
    let active = q.select(keys, values: data, reference: 36.1)
    precondition(active.cpu.count == 2 && active.gpu.isEmpty && active.battery == ["TB0T"])
    data["Tp00"] = 138
    precondition(q.select(keys, values: data, reference: 65).keys.count == 2)
    data["Tp00"] = .nan
    precondition(q.select(keys, values: data, reference: nil).cpu == ["Te01"])
    data["Te01"] = 0
    precondition(q.select(keys, values: data, reference: nil).cpu.isEmpty)
    for device in [Hardware(model: "Mac15,12", chip: "Intel"), Hardware(model: "", chip: "Apple M3")] {
        let unsupported = Sensor(hardware: device)
        let reading = unsupported.read()
        precondition(reading.peak == nil && reading.diagnostic?.state == .unsupported)
        precondition(!reading.passedValidation && unsupported.inventory.isEmpty && unsupported.active.keys.isEmpty)
    }
    let pack = Channels(battery: Sensor.battery)
    let cells = ["TB0T": 37.2, "TB1T": 36.8, "TB2T": 60]
    for round in 1...3 {
        let checked = q.select(pack, values: cells, reference: nil)
        precondition(checked.battery.count == (round == 3 ? 2 : 0))
    }
    precondition(q.select(pack, values: cells, reference: 18).battery.isEmpty)
    checkBatteryQualification()
    checkVerifiedChannels()
    checkExperimentalChannels()
}

private func checkIntelDiscovery() {
    let host = Hardware(model: "MacBookPro16,1", chip: "Intel(R) Core(TM) i9 CPU")
    precondition(host.support == .experimental && host.chip == "Intel")
    precondition(Hardware(model: "iMacPro1,1", chip: "Intel(R) Xeon(R) W").support == .experimental)
    typealias Format = Sensor.TemperatureFormat
    precondition(Format(type: 0x73703738, bytes: 2) == .fixed)
    precondition(Format(type: 0x73703738, bytes: 4) == nil)
    precondition(Format(type: 0x666c7420, bytes: 2) == nil)
    precondition(Format(type: 0, bytes: 4) == nil)
    precondition(Format.float.decode(Float.nan.bitPattern) == nil)
    precondition(Format.float.decode(Float(75.25).bitPattern) == 75.25)
    precondition(Format.fixed.decode(0xabcd8032) == 50.5)
    precondition(Format.fixed.decode(0x80ff) == -0.5)
    let keys = ["TC0D", "TC1C", "TG0D", "TG0P", "TB0T", "Tg0C", "Tp00", "TCMz", "TC0D"]
    let groups = Channels.candidates(keys, intel: true)
    precondition(groups.cpu == ["TC0D", "TC1C"] && groups.gpu == ["TG0D", "TG0P"])
    precondition(groups.battery == ["TB0T"] && groups.other.isEmpty)
    precondition(Channels.candidates(keys).cpu == ["Tp00"])
    var validation = ChannelValidation()
    // The first three readings move by less than the 0.05°C qualification threshold.
    for (round, sample) in [UInt32(0x0032), 0x0132, 0x0232, 0x2032, 0x3032].enumerated() {
        var data = Dictionary(uniqueKeysWithValues: groups.keys.map { ($0, Format.fixed.decode(sample)!) })
        data["TB0T"] = 32
        if round == 4 { data["TC0D"] = nil; data["TC1C"] = -0.5 }
        let reading = validation.evaluate(host, candidates: groups, inventory: keys,
                                          values: data, reference: 32, batteryExpected: true)
        precondition(reading.passedValidation == (round == 3))
        if round == 4 { precondition(reading.cpuMax == nil && reading.diagnostic?.state == .partial) }
    }
}

private func checkBatteryQualification() {
    let pack = Channels(battery: Sensor.battery)
    for verified in [true, false] {
        var q = Qualification()
        func check(_ values: [String: Double], _ reference: Double? = nil) -> [String] {
            q.select(pack, values: values, reference: reference, verified: verified).battery
        }
        let readings = ["TB0T": 82.0, "TB1T": 85, "TB2T": 86]
        precondition(check(readings, 83) == ["TB0T", "TB1T"])
        precondition(check(readings, 79) == ["TB0T"])
        precondition(check(readings, 78.99).isEmpty)
        precondition(check(["TB0T": 1, "TB1T": 0.99], 1) == ["TB0T"])
        precondition(check(readings, .nan).isEmpty)
        precondition(check(readings, 189).isEmpty)
        precondition(check(["TB0T": 82, "TB2T": 84]).isEmpty)
        for round in 1...3 {
            precondition(check(readings) == (round == 3 ? ["TB0T", "TB1T"] : []))
        }
        precondition(check(["TB0T": 82]).isEmpty)
        precondition(check(readings).isEmpty)
    }
}

private func checkVerifiedChannels() {
    let device = Hardware(model: "Mac15,12", chip: "Apple M3")
    let groups = Channels(cpu: ["Tp00", "Tp01"], gpu: ["Tg0C"], battery: ["TB0T"], other: ["TH0T"])
    var validation = ChannelValidation()
    func read(_ values: [String: Double]) -> Reading {
        validation.evaluate(device, candidates: groups, inventory: groups.keys,
                            values: values, reference: 35, batteryExpected: true)
    }
    let good = ["Tp00": 115.0, "Tp01": 45, "Tg0C": 44, "TB0T": 35]
    let ready = read(good)
    precondition(ready.passedValidation && ready.cpuMax == 115 && ready.cpuAverage == 80)
    let partial = read(["Tp00": -12, "Tp01": 48, "Tg0C": .nan, "TB0T": 189, "TH0T": 140])
    precondition(!partial.passedValidation && partial.diagnostic?.state == .partial)
    precondition(partial.peak == 140 && partial.cpuAverage == 48 && partial.gpuAverage == nil && partial.battery == nil)
    precondition(validation.active.keys == ["Tp01", "TH0T"])
    let noBattery = read(["Tp00": 65, "Tg0C": 55, "TB0T": 44])
    precondition(noBattery.hasProcessorReadings && !noBattery.passedValidation && noBattery.diagnostic?.state == .partial)
    for round in 1...3 {
        let empty = read([:])
        precondition(empty.diagnostic?.state == (round == 3 ? .unavailable : .checking))
        precondition(empty.peak == nil && empty.battery == nil && validation.active.keys.isEmpty)
    }
    precondition(read(good).passedValidation)
    for round in 1...12 {
        let cells = read(["TB0T": 36, "TH0T": 154])
        precondition(cells.battery == 36 && cells.peak == nil && cells.source == nil)
        precondition(cells.diagnostic?.state == (round == 12 ? .validationTimeout : .partial))
        precondition(cells.diagnostic?.accepted["battery"] == ["TB0T"] && !cells.passedValidation)
        if round == 12 {
            let retry = Sensor.Retry(diagnostic: cells.diagnostic!, started: 20)
            let waiting = retry.pending(at: 29.999)
            precondition(waiting?.diagnostic == cells.diagnostic && waiting?.battery == nil)
            precondition(retry.pending(at: 30) == nil)
        }
    }
    precondition(read(good).passedValidation)
}

private func checkExperimentalChannels() {
    let desktop = Hardware(model: "Macmini9,1", chip: "Apple M1")
    let groups = Channels.candidates(["Tp00", "Te01", "Tg04", "Tg05"])
    var validation = ChannelValidation()
    func read(_ values: [String: Double]) -> Reading {
        validation.evaluate(desktop, candidates: groups, inventory: groups.keys,
                            values: values, reference: nil, batteryExpected: false)
    }
    let fixed = ["Tp00": 50.0, "Te01": 45, "Tg04": 40, "Tg05": 41]
    for round in 1...12 {
        let reading = read(fixed)
        precondition(reading.diagnostic?.state == (round == 12 ? .validationTimeout : .checking))
        precondition(reading.peak == nil && !reading.passedValidation)
    }
    // 重新连接清空旧证据，新一轮需要完整三批有效值。
    validation = ChannelValidation()
    precondition(read(fixed).peak == nil)
    precondition(read(fixed.mapValues { $0 + 1 }).peak == nil)
    let ready = read(fixed.mapValues { $0 + 2 })
    precondition(ready.passedValidation && ready.battery == nil && ready.diagnostic?.support == .experimental)
    let hot = read(["Tp00": 153, "Te01": 50, "Tg04": .infinity, "Tg05": 0])
    precondition(hot.peak == 153 && hot.diagnostic?.state == .partial && !hot.passedValidation)
    precondition(!read(fixed).passedValidation)
    precondition(!read(fixed.mapValues { $0 + 1 }).passedValidation)
    precondition(read(fixed.mapValues { $0 + 2 }).passedValidation)
}
