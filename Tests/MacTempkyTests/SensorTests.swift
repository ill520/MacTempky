func runSensorTests() {
    let keys = Sensor.cpu + Sensor.gpu + Sensor.battery + Sensor.other
    precondition(Set(keys).count == keys.count)
    precondition(keys.allSatisfy { $0.utf8.count == 4 && $0.first == "T" })
    precondition(Sensor.cpu.count == 68 && Sensor.gpu.count == 12 && Sensor.battery.count == 3)

    // 相同温度的不同通道仍分别参与平均。GPU 局部热点高于四项展示值。
    let sample = Sensor.summarize([
        "Tp00": 65, "Tp01": 65, "Te04": 80, "Tg0C": 40, "Tg0D": 100,
        "TB0T": 36, "TB1T": 39, "TB2T": 37
    ])
    precondition(sample == Reading(peak: 100, source: "GPU", cpuAverage: 70, cpuMax: 80,
                                   gpuAverage: 70, battery: 39))

    let other = Sensor.summarize(["Tp00": 80, "TH0T": 131.5, "TB1T": .nan])
    precondition(other == Reading(peak: 131.5, source: "TH0T", cpuAverage: 80, cpuMax: 80,
                                  gpuAverage: nil, battery: nil))
    let battery = Sensor.summarize(["TB0T": 38, "TB1T": .infinity, "TB2T": 36])
    precondition(battery == Reading(peak: 38, source: "电池", cpuAverage: nil, cpuMax: nil,
                                    gpuAverage: nil, battery: 38))
    let negative = Sensor.summarize(["Tp00": -12, "Te04": -8])
    precondition(negative.peak == -8 && negative.source == "CPU" && negative.cpuAverage == -10)

    // 无有效读数的下一轮不能继承旧峰值或补零，未知前缀匹配也不能混入。
    precondition(Sensor.summarize([:]) == .missing)
    precondition(Sensor.summarize([
        "Tp00": 0, "Te04": -128, "Tg0C": 255, "TB0T": .nan, "TB1T": -.infinity,
        "TB2T": .infinity, "Tz11": 42, "Ta05": -3.6, "TpZZ": 105
    ]) == .missing)
}
