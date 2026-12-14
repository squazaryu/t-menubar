import CoreGraphics
import MenuBarCore

/// The observed status items are separate from macOS's saved Allow in Menu Bar
/// preference and from the optional image captured for an item.
struct MenuBarPresence: Equatable {
    let visibleIDs: [String]
    let seenIDs: Set<String>

    init(items: [NativeStatusItem], strip: CGRect, previouslySeen: Set<String> = []) {
        var seenThisTime: Set<String> = []
        visibleIDs = items
            .filter { !$0.bounds.isEmpty && strip.contains($0.bounds) }
            .sorted { ($0.bounds.minX, $0.bounds.minY, $0.bundleID) < ($1.bounds.minX, $1.bounds.minY, $1.bundleID) }
            .map(\.bundleID)
            .filter { !$0.isEmpty && seenThisTime.insert($0).inserted }
        seenIDs = previouslySeen.union(seenThisTime)
    }
}

struct GroupLayoutRows {
    let visible: [String]
    let hidden: [String]
    let alwaysHidden: [String]
    let savedUnconfirmed: [String]

    init(profile: GroupProfile, owners: [MenuBarOwner], presence: MenuBarPresence?) {
        let byID = Dictionary(owners.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let current = presence?.visibleIDs ?? []
        let observed = Set(current)
        let visibleCandidates = current.filter { id in
            guard let owner = byID[id] else { return false }
            return profile.lane(for: id) == .visible && (owner.isAllowed || owner.isManaged)
        }
        visible = profile.orderedIDs(in: .visible, available: visibleCandidates)
        func confirmed(_ id: String) -> Bool {
            if observed.contains(id) { return true }
            guard presence?.seenIDs.contains(id) == true, let owner = byID[id] else { return false }
            // A previously observed item can still be represented in its hidden
            // lane while T-MenuBar actually owns the disabled switch.
            return owner.isManaged && !owner.isAllowed
        }
        hidden = profile.orderedIDs(in: .hidden).filter(confirmed)
        alwaysHidden = profile.orderedIDs(in: .alwaysHidden).filter(confirmed)
        savedUnconfirmed = profile.orderedBundleIDs.filter { !confirmed($0) }
    }

    func ids(in lane: GroupProfile.Lane) -> [String] {
        switch lane {
        case .visible: visible
        case .hidden: hidden
        case .alwaysHidden: alwaysHidden
        }
    }
}
