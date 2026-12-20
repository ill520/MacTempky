struct Reading: Sendable, Equatable, Codable {
    let peak: Double?
    let source: String?
    let cpuAverage: Double?
    let cpuMax: Double?
    let gpuAverage: Double?
    let battery: Double?
    var diagnostic: Diagnostic?

    var hasProcessorReadings: Bool { cpuMax != nil && gpuAverage != nil }
    var passedValidation: Bool { hasProcessorReadings && diagnostic?.state == .ready }

    static let missing = Reading(peak: nil, source: nil, cpuAverage: nil,
                                 cpuMax: nil, gpuAverage: nil, battery: nil)
}
