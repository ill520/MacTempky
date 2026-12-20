func runHardwareTests() {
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
    let unsupported = Sensor(hardware: Hardware(model: "Mac15,12", chip: "Intel"))
    precondition(unsupported.read().peak == nil)
    let pack = Channels(battery: Sensor.battery)
    let cells = ["TB0T": 37.2, "TB1T": 36.8, "TB2T": 60]
    for round in 1...3 {
        let checked = q.select(pack, values: cells, reference: nil)
        precondition(checked.battery.count == (round == 3 ? 2 : 0))
    }
    precondition(q.select(pack, values: cells, reference: 18).battery.isEmpty)
}
