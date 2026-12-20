struct Reading: Sendable, Equatable {
    let peak: Double?
    let source: String?
    let cpuAverage: Double?
    let cpuMax: Double?
    let gpuAverage: Double?
    let battery: Double?
    var diagnostic: Diagnostic?

    static let missing = Reading(peak: nil, source: nil, cpuAverage: nil,
                                 cpuMax: nil, gpuAverage: nil, battery: nil)
}
