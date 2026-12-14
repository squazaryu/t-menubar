import Foundation

public struct GroupProfile: Codable, Equatable, Identifiable {
    public static let baseID = UUID(uuidString: "BE11FC5D-B118-41D9-BE7C-36CA4558C123")!

    public let id: UUID
    public var name: String
    public var selection: [String: String]

    public init(id: UUID = UUID(), name: String, selection: [String: String] = [:]) {
        self.id = id
        self.name = name
        self.selection = selection
    }
}

/// The key is independent of display order, mirroring, coordinates and scaling.
public struct DisplaySetup: Equatable {
    public let key: String

    public init?(displayIDs: [UUID]) {
        guard !displayIDs.isEmpty else { return nil }
        key = Set(displayIDs.map(\.uuidString)).sorted().joined(separator: ",")
    }
}

public struct GroupProfiles: Codable, Equatable {
    public internal(set) var profiles: [GroupProfile]
    public internal(set) var manualID: UUID
    public internal(set) var displayProfiles: [String: UUID] = [:]

    public init(legacySelection: [String: String]) {
        profiles = [GroupProfile(id: GroupProfile.baseID, name: "Основной", selection: legacySelection)]
        manualID = GroupProfile.baseID
    }

    public func profile(for id: UUID) -> GroupProfile? {
        profiles.first { $0.id == id }
    }

    public func assignedProfile(for setup: DisplaySetup?) -> UUID? {
        setup.flatMap { displayProfiles[$0.key] }
    }

    var isValid: Bool {
        let ids = Set(profiles.map(\.id))
        return ids.count == profiles.count && ids.contains(GroupProfile.baseID)
            && ids.contains(manualID) && displayProfiles.values.allSatisfy(ids.contains)
    }

    func validatedName(_ name: String, ignoring id: UUID? = nil) throws -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(clean.count), clean.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw VisibilityFailure("Введите название от 1 до 40 символов в одну строку.")
        }
        guard !profiles.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame })
        else { throw VisibilityFailure("Такой профиль уже существует.") }
        return clean
    }
}
