import Foundation

@MainActor
public protocol MenuBarSwitchStorage {
    func read() throws -> Data
    func write(_ data: Data) throws
}

@MainActor
public protocol MenuBarSwitchJournal {
    func readOwnedSwitches() throws -> Set<String>
    func saveOwnedSwitches(_ owners: Set<String>) throws
}

@MainActor
public struct MenuBarSwitchSession {
    private let storage: any MenuBarSwitchStorage
    private let journal: any MenuBarSwitchJournal

    public init(storage: any MenuBarSwitchStorage, journal: any MenuBarSwitchJournal) {
        self.storage = storage
        self.journal = journal
    }

    public func states() throws -> [String: Bool] {
        try document().states
    }

    public func document() throws -> MenuBarPreferenceDocument {
        try MenuBarPreferenceDocument(data: storage.read())
    }

    public func hasPendingChanges() throws -> Bool {
        try !managedBundleIDs().isEmpty
    }

    public func managedBundleIDs() throws -> Set<String> {
        try journal.readOwnedSwitches()
    }

    public func setRevealed(_ bundleID: String, revealed: Bool) throws {
        guard try managedBundleIDs().contains(bundleID) else {
            throw VisibilityFailure("T‑MenuBar не менял видимость этого приложения.")
        }
        try writeSwitch(bundleID, allowed: revealed)
    }

    public func setCollapsedMembership(_ bundleID: String, included: Bool) throws {
        let originalOwners = try managedBundleIDs()
        if !included && !originalOwners.contains(bundleID) { return }

        let before = try storage.read()
        let document = try MenuBarPreferenceDocument(data: before)
        guard let original = document.states[bundleID] else {
            throw VisibilityFailure("Для «\(bundleID)» нет переключателя в настройках строки меню.")
        }
        // An app disabled outside T‑MenuBar must stay disabled after Show All.
        if included && !original { return }

        let nextOwners = included ? originalOwners.union([bundleID]) : originalOwners.subtracting([bundleID])
        let desired = !included
        let updated = try document.settingAllowed([bundleID: desired])
        let claimed = included && nextOwners != originalOwners

        // Record ownership before disabling an app. Keep it until restoration finishes.
        if claimed { try journal.saveOwnedSwitches(nextOwners) }
        do {
            if updated != before { try requireUnchanged(before) }
        } catch {
            if claimed {
                do { try journal.saveOwnedSwitches(originalOwners) }
                catch { throw VisibilityReleaseFailure() }
            }
            throw error
        }

        do {
            if updated != before {
                try storage.write(updated)
                try verify([bundleID: desired])
            }
            if !included { try journal.saveOwnedSwitches(nextOwners) }
        } catch {
            // This edit owns one switch. The rest of the collapsed group stays in place.
            do {
                try writeSwitch(bundleID, allowed: original)
                try journal.saveOwnedSwitches(originalOwners)
            } catch {
                throw VisibilityReleaseFailure()
            }
            throw error
        }
    }

    /// Replace a collapsed profile in a single write. Only claim switches
    /// that were enabled or were already owned by this session.
    public func switchCollapsedGroup(to bundleIDs: Set<String>) throws -> Bool {
        let oldOwners = try managedBundleIDs()
        let before = try storage.read()
        let document = try MenuBarPreferenceDocument(data: before)
        let states = document.states
        let nextOwners = bundleIDs.filter { id in
            states[id] != nil && (oldOwners.contains(id) || states[id] == true)
        }
        var changes = [String: Bool]()
        for id in nextOwners where states[id] == true { changes[id] = false }
        for id in oldOwners.subtracting(nextOwners) where states[id] == false { changes[id] = true }
        let updated = try document.settingAllowed(changes)
        let recoveryOwners = oldOwners.union(nextOwners)
        if recoveryOwners != oldOwners { try journal.saveOwnedSwitches(recoveryOwners) }
        do {
            try requireUnchanged(before)
        } catch {
            if recoveryOwners != oldOwners {
                do { try journal.saveOwnedSwitches(oldOwners) }
                catch { throw VisibilityReleaseFailure() }
            }
            throw error
        }

        do {
            if !changes.isEmpty {
                try storage.write(updated)
                try verify(changes)
            }
            if nextOwners != recoveryOwners { try journal.saveOwnedSwitches(nextOwners) }
        } catch {
            do {
                if !changes.isEmpty {
                    let current = try storage.read()
                    let latest = try MenuBarPreferenceDocument(data: current)
                    let rollback = states.filter { changes[$0.key] != nil && latest.states[$0.key] == changes[$0.key] }
                    if !rollback.isEmpty {
                        try requireUnchanged(current)
                        try storage.write(latest.settingAllowed(rollback))
                        try verify(rollback)
                    }
                }
                try journal.saveOwnedSwitches(oldOwners)
            } catch {
                throw VisibilityReleaseFailure()
            }
            throw error
        }
        return !nextOwners.isEmpty
    }

    private func writeSwitch(_ bundleID: String, allowed: Bool) throws {
        let before = try storage.read()
        let document = try MenuBarPreferenceDocument(data: before)
        let updated = try document.settingAllowed([bundleID: allowed])
        guard updated != before else { return }
        try requireUnchanged(before)
        try storage.write(updated)
        try verify([bundleID: allowed])
    }

    private func requireUnchanged(_ before: Data) throws {
        guard try storage.read() == before else {
            throw VisibilityFailure("Настройки строки меню изменились. Повторите действие.")
        }
    }

    public func hide(_ bundleIDs: Set<String>) throws {
        guard try !hasPendingChanges() else { throw VisibilityReleaseFailure() }
        let before = try storage.read()
        let document = try MenuBarPreferenceDocument(data: before)
        let states = document.states
        guard bundleIDs.contains(where: { states[$0] != nil }) else {
            throw VisibilityFailure("В этом профиле нет приложений с зарегистрированными переключателями строки меню.")
        }
        let owned = bundleIDs.filter { states[$0] == true }
        guard !owned.isEmpty else {
            throw VisibilityFailure("Системные переключатели выбранных приложений уже выключены.")
        }
        let changes = Dictionary(uniqueKeysWithValues: owned.map { ($0, false) })
        let replacement = try document.settingAllowed(changes)

        // The journal must reach disk even if the process exits just after the system write.
        try journal.saveOwnedSwitches(owned)
        do {
            guard try storage.read() == before else {
                throw VisibilityFailure("Настройки строки меню изменились. Повторите скрытие.")
            }
        } catch {
            try journal.saveOwnedSwitches([])
            throw error
        }

        do {
            try storage.write(replacement)
            try verify(changes)
        } catch {
            do {
                try restore()
            } catch {
                throw VisibilityReleaseFailure()
            }
            throw error
        }
    }

    public func restore() throws {
        let owned = try journal.readOwnedSwitches()
        guard !owned.isEmpty else { return }

        let before = try storage.read()
        let document = try MenuBarPreferenceDocument(data: before)
        let changes = Dictionary(uniqueKeysWithValues: owned.filter { document.states[$0] == false }.map { ($0, true) })
        if !changes.isEmpty {
            let replacement = try document.settingAllowed(changes)
            guard try storage.read() == before else {
                throw VisibilityFailure("Настройки строки меню изменились. Повторите восстановление.")
            }
            try storage.write(replacement)
            try verify(changes)
        }
        try journal.saveOwnedSwitches([])
    }

    private func verify(_ changes: [String: Bool]) throws {
        let state = try states()
        guard changes.allSatisfy({ state[$0.key] == $0.value }) else {
            throw VisibilityFailure("macOS не подтвердила изменение переключателей строки меню.")
        }
    }
}
