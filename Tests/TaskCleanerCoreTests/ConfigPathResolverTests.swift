import XCTest
@testable import TaskCleanerCore

final class ConfigPathResolverTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)

    func testCanonicalMtcConfigPreferredOverLegacyForBothFileAndDirectory() {
        let locations = ConfigLocations(homeDirectory: home)
        let bothExist: Set<String> = [
            locations.primaryFile.path,
            locations.legacyFile.path,
            locations.primaryDirectory.path,
            locations.legacyDirectory.path
        ]

        XCTAssertEqual(
            ConfigPathResolver.existingConfigFile(locations: locations) { bothExist.contains($0) },
            locations.primaryFile
        )
        XCTAssertEqual(
            ConfigPathResolver.preferredConfigDirectory(locations: locations) { bothExist.contains($0) },
            locations.primaryDirectory
        )
    }

    func testLegacyConfigFallbackWhenPrimaryAbsent() {
        let locations = ConfigLocations(homeDirectory: home)
        let legacyOnly: Set<String> = [
            locations.legacyFile.path,
            locations.legacyDirectory.path
        ]

        XCTAssertEqual(
            ConfigPathResolver.existingConfigFile(locations: locations) { legacyOnly.contains($0) },
            locations.legacyFile
        )
        XCTAssertEqual(
            ConfigPathResolver.preferredConfigDirectory(locations: locations) { legacyOnly.contains($0) },
            locations.legacyDirectory
        )
    }

    func testDefaultsToCanonicalDirectoryWhenNeitherExists() {
        let locations = ConfigLocations(homeDirectory: home)

        XCTAssertNil(ConfigPathResolver.existingConfigFile(locations: locations) { _ in false })
        XCTAssertEqual(
            ConfigPathResolver.preferredConfigDirectory(locations: locations) { _ in false },
            locations.primaryDirectory
        )
    }
}
