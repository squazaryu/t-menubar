import MenuBarCore
@testable import TMenuBar
import XCTest

final class IconInventoryTests: XCTestCase {
    func testRowsSeparateGroupVisibleAndUnavailableWithoutTreatingAHiddenMemberAsDisabled() {
        let inventory = IconInventory(owners: [
            MenuBarOwner(id: "test.hidden", name: "Hidden", isAllowed: false, isManaged: true),
            MenuBarOwner(id: "test.temporary", name: "Temporary", isAllowed: true, isManaged: true),
            MenuBarOwner(id: "test.visible", name: "Visible", isAllowed: true),
            MenuBarOwner(id: "test.disabled", name: "Disabled", isAllowed: false),
        ], selection: ["test.hidden": "Hidden", "test.temporary": "Temporary", "test.missing": "Closed"],
            state: .hidden)

        XCTAssertEqual(inventory.entries(in: .group, filter: .all, search: "").map(\.status), [.hidden, .temporarilyShown])
        XCTAssertEqual(inventory.entries(in: .visible, filter: .all, search: "").map(\.id), ["test.visible"])
        let unavailable = inventory.entries(in: .unavailable, filter: .all, search: "")
        XCTAssertEqual(unavailable.map(\.status), [.notRunning, .systemDisabled])
        XCTAssertEqual(unavailable.map(\.canEdit), [true, false])
    }

    func testSearchingByNameAndIdentifierRespectsTheSelectedFilter() {
        let inventory = IconInventory(owners: [
            MenuBarOwner(id: "local.example.reader", name: "PDF Reader", isAllowed: true),
        ], selection: ["local.example.archive": "Архив"], state: .shown)

        XCTAssertEqual(inventory.entries(in: .visible, filter: .all, search: " READER ").map(\.id),
                       ["local.example.reader"])
        XCTAssertTrue(inventory.entries(in: .visible, filter: .unavailable, search: "reader").isEmpty)
        XCTAssertEqual(inventory.entries(in: .unavailable, filter: .group, search: "example.archive").map(\.id),
                       ["local.example.archive"])
    }
}
