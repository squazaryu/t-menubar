import Foundation
import MenuBarCore

struct IconInventory {
    enum Section: String, CaseIterable, Identifiable {
        case group = "В группе скрытия"
        case visible = "Остаются в строке"
        case unavailable = "Недоступны"

        var id: Self { self }
    }

    enum Status: Equatable {
        case ordinary, hidden, temporarilyShown, systemDisabled, notRunning

        var title: String? {
            switch self {
            case .ordinary: nil
            case .hidden: "Скрыто"
            case .temporarilyShown: "Временно видно"
            case .systemDisabled: "Выключено в macOS"
            case .notRunning: "Значок сейчас недоступен"
            }
        }
    }

    struct Row: Identifiable {
        let id: String
        let name: String
        let owner: MenuBarOwner?
        let included: Bool
        let status: Status

        var section: Section {
            if status == .systemDisabled || status == .notRunning { return .unavailable }
            return included ? .group : .visible
        }

        var canEdit: Bool { included || status != .systemDisabled }
    }

    let rows: [Row]

    init(owners: [MenuBarOwner], selection: [String: String], state: GroupState) {
        let observed = Set(owners.map(\.id))
        let running = owners.map { owner in
            let status: Status
            if state == .hidden, owner.isManaged {
                status = owner.isAllowed ? .temporarilyShown : .hidden
            } else {
                status = owner.isAllowed ? .ordinary : .systemDisabled
            }
            return Row(id: owner.id, name: owner.name, owner: owner, included: selection[owner.id] != nil, status: status)
        }
        let missing = selection.compactMap { id, name in
            observed.contains(id) ? nil : Row(id: id, name: name, owner: nil, included: true, status: .notRunning)
        }
        rows = (running + missing).sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    func entries(in section: Section, filter: ApplicationFilter, search: String) -> [Row] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return rows.filter { row in
            guard row.section == section else { return false }
            switch filter {
            case .group: guard row.included else { return false }
            case .unavailable: guard section == .unavailable else { return false }
            case .all: break
            }
            return query.isEmpty || row.name.localizedStandardContains(query)
                || row.id.localizedCaseInsensitiveContains(query)
        }
    }
}
