import CoreFoundation
import Foundation

public struct MenuBarPreferenceDocument {
    private struct Entry {
        let valueIndex: Int
        let value: [String: Any]
        let isAllowed: Bool
    }

    private let originalData: Data
    private let pairs: [Any]
    private let entries: [String: Entry]

    public var states: [String: Bool] {
        entries.mapValues(\.isAllowed)
    }

    public func referencesDifferentExecutable(for bundleID: String, runningAt executable: URL) -> Bool {
        guard let locations = entries[bundleID]?.value["menuItemLocations"] as? [[String: Any]],
              !locations.isEmpty else { return false }
        // Bundle-based items and unknown formats cannot be diagnosed from paths.
        let paths = locations.compactMap { location -> URL? in
            guard let binary = location["adhocBinary"] as? [String: Any],
                  let reference = binary["_0"] as? [String: Any],
                  let relative = reference["relative"] as? String,
                  let url = URL(string: relative), url.isFileURL else { return nil }
            return url.standardizedFileURL.resolvingSymlinksInPath()
        }
        guard paths.count == locations.count else { return false }
        let runningPath = executable.standardizedFileURL.resolvingSymlinksInPath().path
        return paths.allSatisfy { $0.path != runningPath }
    }

    public init(data: Data) throws {
        guard let pairs = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [Any],
              pairs.count.isMultiple(of: 2) else {
            throw DocumentError.invalidPairs
        }

        var entries: [String: Entry] = [:]
        for keyIndex in stride(from: 0, to: pairs.count, by: 2) {
            guard let key = pairs[keyIndex] as? [String: Any], let bundle = key["bundle"] else {
                continue
            }
            let valueIndex = keyIndex + 1
            guard let bundle = bundle as? [String: Any],
                  let bundleID = bundle["_0"] as? String, !bundleID.isEmpty,
                  let value = pairs[valueIndex] as? [String: Any],
                  let allowed = value["isAllowed"] as? NSNumber,
                  CFGetTypeID(allowed) == CFBooleanGetTypeID() else {
                throw DocumentError.invalidBundleEntry
            }
            guard entries[bundleID] == nil else {
                throw DocumentError.duplicateBundle(bundleID)
            }
            entries[bundleID] = Entry(valueIndex: valueIndex, value: value, isAllowed: allowed.boolValue)
        }

        self.originalData = data
        self.pairs = pairs
        self.entries = entries
    }

    public func settingAllowed(_ changes: [String: Bool]) throws -> Data {
        var updatedPairs = pairs
        var didChange = false
        for (bundleID, allowed) in changes {
            guard let entry = entries[bundleID] else {
                throw DocumentError.missingBundle(bundleID)
            }
            guard entry.isAllowed != allowed else { continue }
            var value = entry.value
            value["isAllowed"] = allowed
            updatedPairs[entry.valueIndex] = value
            didChange = true
        }

        guard didChange else { return originalData }
        return try PropertyListSerialization.data(fromPropertyList: updatedPairs, format: .binary, options: 0)
    }
}

private enum DocumentError: LocalizedError {
    case invalidPairs
    case invalidBundleEntry
    case duplicateBundle(String)
    case missingBundle(String)

    var errorDescription: String? {
        switch self {
        case .invalidPairs:
            return "Настройки строки меню macOS имеют неожиданный формат."
        case .invalidBundleEntry:
            return "Настройки строки меню macOS содержат некорректную запись приложения."
        case .duplicateBundle(let bundleID):
            return "В настройках строки меню macOS несколько записей для «\(bundleID)»."
        case .missingBundle(let bundleID):
            return "В настройках строки меню macOS отсутствует запись для «\(bundleID)»."
        }
    }
}
