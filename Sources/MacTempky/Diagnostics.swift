import AppKit
import UniformTypeIdentifiers

// Only these fields may leave memory, and only via the explicit save action.
struct Diagnostic: Sendable, Equatable, Codable {
    enum State: String, Codable, Sendable {
        case checking, ready, unavailable, unsupported, noChannels
        case partial, validationTimeout, timeout
    }

    let schema: Int
    let model: String
    let chip: String
    let support: Support
    let state: State
    let macOS: String
    let version: String
    let temperatureKeys: [String]
    let accepted: [String: [String]]

    init(_ hardware: Hardware, state: State, inventory: [String] = [], active: Channels = Channels()) {
        schema = 1
        model = hardware.model
        chip = hardware.chip
        support = hardware.support
        self.state = state
        let os = ProcessInfo.processInfo.operatingSystemVersion
        macOS = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "test"
        temperatureKeys = inventory
        accepted = ["cpu": active.cpu, "gpu": active.gpu, "battery": active.battery, "other": active.other]
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    func write(to url: URL) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "json" else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try data().write(to: url, options: .atomic)
    }

    var status: String {
        switch state {
        case .unsupported: return "暂不支持此机型"
        case .unavailable: return "读取失败，稍后重试"
        case .noChannels: return "未找到可用测点"
        case .checking: return "正在校验测点"
        case .partial: return "部分测点不可用"
        case .validationTimeout: return "未通过测点校验，稍后重试"
        case .timeout: return "读取超时，正在重连"
        case .ready: return support == .experimental ? "实验测温" : "实时温度"
        }
    }

    @MainActor func export() {
        let dialog = NSSavePanel()
        dialog.title = "导出兼容性报告"
        dialog.message = "仅保存机型、芯片、系统与应用版本、测点键名和校验状态。无温度值和序列号，不会上传。"
        dialog.nameFieldStringValue = "MacTempky-diagnostic.json"
        dialog.allowedContentTypes = [.json]
        dialog.canCreateDirectories = true
        NSApp.activate()
        dialog.begin { response in
            guard response == .OK, let url = dialog.url else { return }
            do { try self.write(to: url) }
            catch {
                let alert = NSAlert()
                alert.messageText = "无法保存兼容性报告"
                alert.informativeText = "请确认文件名以 .json 结尾，选择可写目录并检查剩余空间。"
                alert.runModal()
            }
        }
    }
}
