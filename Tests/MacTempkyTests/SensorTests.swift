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
    precondition(battery == Reading(peak: nil, source: nil, cpuAverage: nil, cpuMax: nil,
                                    gpuAverage: nil, battery: 38))
    precondition(Sensor.summarize(["TH0T": 155]) == .missing)
    precondition(Sensor.summarize(["Tp00": -12, "Te04": -8, "TB0T": 189]) == .missing)
    let limits = Sensor.summarize(["Tp00": 5, "Te04": 160, "Tg0C": 4.99, "Tg0D": 160.01,
                                   "TB0T": 85, "TB1T": 85.01, "TH0T": 161])
    precondition(limits == Reading(peak: 160, source: "CPU", cpuAverage: 82.5, cpuMax: 160,
                                   gpuAverage: nil, battery: 85))
    let low = Sensor.summarize(["Tg0D": 5, "TB0T": 1, "TB1T": 0.99])
    precondition(low.peak == 5 && low.battery == 1 && low.source == "GPU")
    let warmer = Sensor.summarize(["Tg0D": 35, "TB0T": 38])
    precondition(warmer.peak == 38 && warmer.source == "电池")

    // 无有效读数的下一轮不能继承旧峰值或补零，未知前缀匹配也不能混入。
    precondition(Sensor.summarize([:]) == .missing)
    precondition(Sensor.summarize([
        "Tp00": 0, "Te04": -128, "Tg0C": 255, "TB0T": .nan, "TB1T": -.infinity,
        "TB2T": .infinity, "Tz11": 42, "Ta05": -3.6, "TpZZ": 105
    ]) == .missing)
}
