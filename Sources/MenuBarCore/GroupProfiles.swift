import Foundation

public struct GroupProfile: Codable, Equatable, Identifiable {
    public static let baseID = UUID(uuidString: "BE11FC5D-B118-41D9-BE7C-36CA4558C123")!

    public enum Placement { case before, after }
    public enum Lane: String, CaseIterable { case visible, hidden, alwaysHidden }

    public let id: UUID
    public var name: String
    public var selection: [String: String]
    private var order: [String]?
    private var alwaysHidden: Set<String>?
    private var visibleOrder: [String]?

    public init(id: UUID = UUID(), name: String, selection: [String: String] = [:], order: [String]? = nil) {
        self.id = id
        self.name = name
        self.selection = selection
        self.order = order
    }

    public var orderedBundleIDs: [String] {
        var remaining = Set(selection.keys)
        let saved = (order ?? []).filter { remaining.remove($0) != nil }
        return saved + remaining.sorted { lhs, rhs in
            let comparison = (selection[lhs] ?? lhs).localizedStandardCompare(selection[rhs] ?? rhs)
            return comparison == .orderedSame ? lhs < rhs : comparison == .orderedAscending
        }
    }

    public var alwaysHiddenIDs: Set<String> {
        (alwaysHidden ?? []).intersection(selection.keys)
    }

    public var hiddenGroupIDs: Set<String> {
        Set(selection.keys).subtracting(alwaysHiddenIDs)
    }

    public func lane(for id: String) -> Lane {
        if selection[id] == nil { return .visible }
        return alwaysHiddenIDs.contains(id) ? .alwaysHidden : .hidden
    }

    public func orderedIDs(in lane: Lane, available: [String] = []) -> [String] {
        guard lane == .visible else {
            return orderedBundleIDs.filter { self.lane(for: $0) == lane }
        }
        var remaining = Set(available)
        let saved = (visibleOrder ?? []).filter { remaining.remove($0) != nil }
        return saved + available.filter { remaining.remove($0) != nil }
    }

    func duplicate(named name: String) -> Self {
        var copy = GroupProfile(name: name, selection: selection, order: orderedBundleIDs)
        copy.alwaysHidden = alwaysHidden
        copy.visibleOrder = visibleOrder
        return copy
    }

    mutating func setSelection(id: String, name: String, included: Bool) {
        var ids = orderedBundleIDs
        selection[id] = included ? name : nil
        if included {
            if !ids.contains(id) { ids.append(id) }
        } else {
            ids.removeAll { $0 == id }
            alwaysHidden?.remove(id)
        }
        order = ids
    }

    mutating func place(
        id: String, name: String, in lane: Lane, relativeTo destination: String?,
        placement: Placement, visibleIDs: [String]
    ) -> Bool {
        guard id != destination else { return false }
        let previous = self.lane(for: id)
        if let destination {
            guard self.lane(for: destination) == lane,
                  lane != .visible || visibleIDs.contains(destination) else { return false }
        }
        if previous != lane {
            setSelection(id: id, name: name, included: lane != .visible)
            var permanent = alwaysHiddenIDs
            if lane == .alwaysHidden { permanent.insert(id) } else { permanent.remove(id) }
            alwaysHidden = permanent.isEmpty ? nil : permanent
            if lane != .visible { visibleOrder?.removeAll { $0 == id } }
        }
        if lane == .visible {
            var ids = orderedIDs(in: .visible, available: visibleIDs.filter { $0 != id })
            if let destination, let index = ids.firstIndex(of: destination) {
                ids.insert(id, at: placement == .before ? index : index + 1)
            } else {
                ids.append(id)
            }
            let unavailable = (visibleOrder ?? []).filter { !ids.contains($0) }
            visibleOrder = ids + unavailable
        } else if let destination {
            _ = move(id: id, relativeTo: destination, placement: placement)
        } else if let last = orderedIDs(in: lane).last, last != id {
            _ = move(id: id, relativeTo: last, placement: .after)
        }
        return true
    }

    mutating func move(id: String, relativeTo destination: String, placement: Placement) -> Bool {
        let previous = orderedBundleIDs
        guard id != destination, selection[id] != nil else { return false }
        var ids = previous.filter { $0 != id }
        guard let index = ids.firstIndex(of: destination) else { return false }
        ids.insert(id, at: placement == .before ? index : index + 1)
        guard ids != previous else { return false }
        order = ids
        return true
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
