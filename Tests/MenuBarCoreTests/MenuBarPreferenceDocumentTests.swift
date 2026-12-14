import Foundation
import MenuBarCore
import XCTest

final class MenuBarPreferenceDocumentTests: XCTestCase {
    func testIdentifiesAnExecutableRegisteredFromAnotherCopy() throws {
        let recorded = URL(fileURLWithPath: "/private/tmp/sample/ExampleStudio.app/Contents/MacOS/ExampleStudio")
        let installed = URL(fileURLWithPath: "/Applications/ExampleStudio.app/Contents/MacOS/ExampleStudio")
        let pathRecord = ["adhocBinary": ["_0": ["relative": recorded.absoluteString]]]
        let bundleRecord = ["bundle": ["_0": "example.bundle"]]
        let data = try PropertyListSerialization.data(fromPropertyList: [
            ["bundle": ["_0": "example.studio"]], ["isAllowed": true, "menuItemLocations": [pathRecord]],
            ["bundle": ["_0": "example.bundle"]], ["isAllowed": true, "menuItemLocations": [bundleRecord]],
            ["bundle": ["_0": "example.mixed"]], ["isAllowed": true, "menuItemLocations": [pathRecord, bundleRecord]]
        ] as [Any], format: .binary, options: 0)
        let document = try MenuBarPreferenceDocument(data: data)

        XCTAssertTrue(document.referencesDifferentExecutable(for: "example.studio", runningAt: installed))
        XCTAssertFalse(document.referencesDifferentExecutable(for: "example.studio", runningAt: recorded))
        XCTAssertFalse(document.referencesDifferentExecutable(for: "example.bundle", runningAt: installed))
        XCTAssertFalse(document.referencesDifferentExecutable(for: "example.mixed", runningAt: installed))
        XCTAssertFalse(document.referencesDifferentExecutable(for: "example.unknown", runningAt: installed))
    }

    private let appID = "example.app"
    private let helperID = "example.app.helper"

    func testUpdatesExactBundleAndPreservesAllOtherPropertiesAndPairs() throws {
        let location = ["kind": "menu", "order": 42] as [String: Any]
        let unknownKey = ["unrecognized": ["_0": appID]]
        let unknownValue: [String: Any] = ["isAllowed": "opaque", "payload": Data([0x82])]
        let appValue: [String: Any] = [
            "isAllowed": true,
            "location": location,
            "menuItemLocations": [location],
            "unrecognized": ["version": 12]
        ]
        let helperValue = ["isAllowed": true, "location": location] as [String: Any]
        let original: [Any] = [unknownKey, unknownValue, key(appID), appValue, key(helperID), helperValue]

        let document = try MenuBarPreferenceDocument(data: encode(original))
        XCTAssertEqual(document.states, [appID: true, helperID: true])

        let modifiedData = try document.settingAllowed([appID: false])
        let modified = try MenuBarPreferenceDocument(data: modifiedData)
        XCTAssertEqual(modified.states, [appID: false, helperID: true])
        XCTAssertEqual(document.states, [appID: true, helperID: true])

        var expected = original
        var updatedApp = appValue
        updatedApp["isAllowed"] = false
        expected[3] = updatedApp
        XCTAssertEqual(try decode(modifiedData), expected as NSArray)
        XCTAssertEqual(try decode(modified.settingAllowed([appID: true])), original as NSArray)
    }

    func testNoOpReturnsOriginalData() throws {
        let original = try encode([key(appID), ["isAllowed": true]])
        let document = try MenuBarPreferenceDocument(data: original)
        XCTAssertEqual(try document.settingAllowed([:]), original)
        XCTAssertEqual(try document.settingAllowed([appID: true]), original)
    }

    func testRejectsMissingBundleEvenWhenOtherChangesAreValid() throws {
        let original = try encode([key(appID), ["isAllowed": true]])
        let document = try MenuBarPreferenceDocument(data: original)
        XCTAssertThrowsError(try document.settingAllowed([appID: false, helperID: false])) { error in
            XCTAssertTrue(error.localizedDescription.contains(self.helperID))
        }
        XCTAssertThrowsError(try document.settingAllowed([appID.uppercased(): false]))
        XCTAssertEqual(try document.settingAllowed([:]), original)
    }

    func testRejectsDuplicateBundle() throws {
        let original = try encode([key(appID), ["isAllowed": true], key(appID), ["isAllowed": false]])
        XCTAssertThrowsError(try MenuBarPreferenceDocument(data: original)) { error in
            XCTAssertTrue(error.localizedDescription.contains(self.appID))
        }
    }

    func testRejectsMalformedRecognizedRows() throws {
        let rows: [[Any]] = [
            [["bundle": ["_0": 42]], ["isAllowed": true]],
            [key(""), ["isAllowed": true]],
            [key(appID), "unexpected value"],
            [key(appID), ["location": "without flag"]],
            [key(appID), ["isAllowed": 1]],
            [key(appID), ["isAllowed": 0]],
            [key(appID), ["isAllowed": "true"]]
        ]
        for row in rows {
            let data = try encode(row)
            XCTAssertThrowsError(try MenuBarPreferenceDocument(data: data), "Accepted \(row)")
        }
    }

    func testRejectsOddArrayAndUnexpectedRoot() throws {
        let oddArray = try encode([key(appID)])
        let unexpectedRoot = try encode(key(appID))
        XCTAssertThrowsError(try MenuBarPreferenceDocument(data: oddArray))
        XCTAssertThrowsError(try MenuBarPreferenceDocument(data: unexpectedRoot))
        XCTAssertThrowsError(try MenuBarPreferenceDocument(data: Data([0x01, 0x02])))
    }

    private func key(_ bundleID: String) -> [String: [String: String]] {
        ["bundle": ["_0": bundleID]]
    }

    private func encode(_ plist: Any) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }

    private func decode(_ data: Data) throws -> NSArray {
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try XCTUnwrap(plist as? NSArray)
    }
}
