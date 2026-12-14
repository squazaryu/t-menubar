import Foundation
@testable import TMenuBar
import XCTest

final class SoftwareUpdatesTests: XCTestCase {
    private let sha = String(repeating: "a", count: 64)

    func testManifestAndNumericVersionOrdering() throws {
        let newer = try SoftwareUpdateRelease.decode(manifest(version: "0.10.0", build: 1))
        let rebuild = try SoftwareUpdateRelease.decode(manifest(version: "0.9.0", build: 43))
        let older = try SoftwareUpdateRelease.decode(manifest(version: "0.8.0", build: 99))
        XCTAssertTrue(newer.isNewer(than: installed("0.9.0", "42")))
        XCTAssertTrue(rebuild.isNewer(than: installed("0.9.0", "42")))
        XCTAssertFalse(rebuild.isNewer(than: installed("0.9.0", "43")))
        XCTAssertFalse(older.isNewer(than: installed("0.9.0", "42")))
        XCTAssertFalse(newer.isNewer(than: installed("0.9.0", "invalid")))
    }

    func testManifestRejectsMalformedFieldsAndOversizedPayloads() {
        for version in ["01.2.3", "1.2", "1.2.3-rc.1", "1.2.3\n", "1.2.$(whoami)", "1.2.18446744073709551616"] {
            XCTAssertThrowsError(try SoftwareUpdateRelease.decode(manifest(version: version)))
        }
        XCTAssertThrowsError(try SoftwareUpdateRelease.decode(manifest(schema: 2)))
        XCTAssertThrowsError(try SoftwareUpdateRelease.decode(manifest(build: 0)))
        XCTAssertThrowsError(try SoftwareUpdateRelease.decode(manifest(sha256: String(repeating: "A", count: 64))))
        XCTAssertThrowsError(try SoftwareUpdateRelease.decode(manifest(sha256: "no_check")))
        XCTAssertThrowsError(try SoftwareUpdateRelease.decode(Data(repeating: 0, count: 4097)))
    }

    @MainActor
    func testBackgroundScheduleAndManualOverride() async throws {
        let suite = "SoftwareUpdatesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var now = Date(timeIntervalSince1970: 1_000_000)
        var fetchCount = 0
        let release = try SoftwareUpdateRelease.decode(manifest(version: "1.2.3", build: 2))
        let service = SoftwareUpdates(defaults: defaults, installedVersion: installed("1.2.3", "1"), fetch: {
            fetchCount += 1
            if fetchCount == 1 { throw URLError(.notConnectedToInternet) }
            return release
        }, now: { now })

        await service.check()
        XCTAssertEqual(service.status, .failed)
        XCTAssertNil(service.lastCheck)
        now += 6 * 3600 - 1
        await service.check()
        XCTAssertEqual(fetchCount, 1)
        now += 1
        await service.check()
        XCTAssertEqual(service.status, .available(release))
        XCTAssertEqual(service.lastCheck, now)
        now += 7 * 24 * 3600 - 1
        await service.check()
        XCTAssertEqual(fetchCount, 2)
        service.automaticChecks = false
        now += 1
        await service.check()
        XCTAssertEqual(fetchCount, 2)
        await service.check(manual: true)
        XCTAssertEqual(fetchCount, 3)
    }

    @MainActor
    func testCachedReleaseReevaluatesInstalledBuildAndNoPublicationIsSeparate() async throws {
        let suite = "SoftwareUpdatesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let release = try SoftwareUpdateRelease.decode(manifest(version: "1.2.3", build: 2))
        let current = SoftwareUpdates(defaults: defaults, installedVersion: installed("1.2.3", "1"), fetch: { release })
        await current.check()
        XCTAssertEqual(current.status, .available(release))

        let updated = SoftwareUpdates(defaults: defaults, installedVersion: installed("1.2.3", "2"), fetch: { nil })
        XCTAssertEqual(updated.status, .upToDate)
        await updated.check(manual: true)
        XCTAssertEqual(updated.status, .noPublishedRelease)

        let reopened = SoftwareUpdates(defaults: defaults, installedVersion: installed("1.2.3", "2"), fetch: { nil })
        XCTAssertEqual(reopened.status, .noPublishedRelease)
    }

    private func installed(_ version: String, _ build: String) -> AppVersion {
        AppVersion(info: ["CFBundleShortVersionString": version, "CFBundleVersion": build])
    }

    private func manifest(schema: Int = 1, version: String = "1.2.3", build: Int = 1, sha256: String? = nil) -> Data {
        try! JSONSerialization.data(withJSONObject: ["schema": schema, "version": version, "build": build, "sha256": sha256 ?? sha])
    }
}
