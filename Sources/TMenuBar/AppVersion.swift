import Foundation

struct AppVersion: Equatable {
    let version: String?
    let build: String?

    static let current = AppVersion(info: Bundle.main.infoDictionary ?? [:])

    init(info: [String: Any]) {
        version = Self.nonemptyString(info["CFBundleShortVersionString"])
        build = Self.nonemptyString(info["CFBundleVersion"])
    }

    var title: String {
        guard let version else { return "Версия недоступна" }
        return "Версия \(version)"
    }

    var fullTitle: String {
        guard let build else { return title }
        return version == nil ? "Сборка \(build)" : "\(title) · сборка \(build)"
    }

    private static func nonemptyString(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
