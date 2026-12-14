import Foundation
@testable import TMenuBar
import XCTest

final class AutomationURLTests: XCTestCase {
    func testCommandsRoundTripThroughTheirPublicAddresses() throws {
        for command in MenuBarCommand.allCases {
            let address = AutomationURL.address(for: command)
            XCTAssertEqual(AutomationURL.command(for: try XCTUnwrap(URL(string: address))), command)
        }
    }

    func testUnrecognizedOrParameterizedRequestsAreIgnored() throws {
        for address in [
            "https://toggle", "tmenubar://unknown", "tmenubar://toggle/action", "tmenubar://toggle?again",
            "tmenubar://show-all#", "tmenubar://search:7", "tmenubar://owner@toggle", "tmenubar:toggle"
        ] {
            XCTAssertNil(AutomationURL.command(for: try XCTUnwrap(URL(string: address))), address)
        }
    }
}
