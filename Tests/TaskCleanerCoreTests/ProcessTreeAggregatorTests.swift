import XCTest
@testable import TaskCleanerCore

final class ProcessTreeAggregatorTests: XCTestCase {
    func testParsePsOutputHandlesPosixAndEuropeanCommaDecimalsAndSpacesInPaths() {
        let sample = """
          PID  PPID    RSS %CPU COMM
          100     1 204800  2.5 /Applications/Parallels Desktop.app/Contents/MacOS/prl_client_app
          101     1 4194304 14,7 /Applications/Parallels Desktop.app/Contents/MacOS/prl_vm_app
          200     1 102400  0,0 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
          201   200  51200  3.2 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer)
        """

        let parsed = ProcessTreeAggregator.parsePsOutput(sample)
        XCTAssertEqual(parsed.count, 4)

        XCTAssertEqual(parsed[100]?.rssBytes, 204_800 * 1024)
        XCTAssertEqual(parsed[100]?.cpuPercent ?? -1, 2.5, accuracy: 0.001)
        XCTAssertEqual(parsed[100]?.commandPath, "/Applications/Parallels Desktop.app/Contents/MacOS/prl_client_app")

        // European locale comma decimal must be parsed cleanly instead of dropping the VM process.
        XCTAssertEqual(parsed[101]?.rssBytes, 4_194_304 * 1024)
        XCTAssertEqual(parsed[101]?.cpuPercent ?? -1, 14.7, accuracy: 0.001)
        XCTAssertEqual(parsed[101]?.commandPath, "/Applications/Parallels Desktop.app/Contents/MacOS/prl_vm_app")

        XCTAssertEqual(parsed[200]?.cpuPercent ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(parsed[201]?.ppid, 200)
        XCTAssertTrue(parsed[201]?.commandPath?.contains("Google Chrome Helper (Renderer)") == true)
    }

    func testExtractAppBundlePathRequiresPathBoundary() {
        XCTAssertEqual(
            ProcessTreeAggregator.extractAppBundlePath(from: "/Applications/Parallels Desktop.app/Contents/MacOS/prl_client_app"),
            "/Applications/Parallels Desktop.app"
        )
        XCTAssertEqual(
            ProcessTreeAggregator.extractAppBundlePath(from: "/Applications/Safari.app"),
            "/Applications/Safari.app"
        )
        // Must NOT falsely match `com.apple.*` substrings.
        XCTAssertNil(
            ProcessTreeAggregator.extractAppBundlePath(from: "/System/Library/CoreServices/com.apple.ControlCenter")
        )
    }

    func testAggregateAttributesBundleOwnershipLineageAndNestedApps() {
        let snapshot: [Int32: SystemProcessRecord] = [
            // Parallels GUI + UID 0 VM process whose PPID is 1 (launchd) but resides inside Parallels bundle
            100: SystemProcessRecord(
                pid: 100, ppid: 1, rssBytes: 200 * 1024 * 1024, cpuPercent: 2.0,
                commandPath: "/Applications/Parallels Desktop.app/Contents/MacOS/prl_client_app"
            ),
            101: SystemProcessRecord(
                pid: 101, ppid: 1, rssBytes: 4096 * 1024 * 1024, cpuPercent: 18.0,
                commandPath: "/Applications/Parallels Desktop.app/Contents/MacOS/prl_vm_app"
            ),
            // Nested app inside parent bundle (must attribute to nested app via longest prefix)
            150: SystemProcessRecord(
                pid: 150, ppid: 1, rssBytes: 50 * 1024 * 1024, cpuPercent: 1.0,
                commandPath: "/Applications/Parallels Desktop.app/Contents/Applications/Parallels Toolbox.app/Contents/MacOS/Toolbox"
            ),
            151: SystemProcessRecord(
                pid: 151, ppid: 1, rssBytes: 30 * 1024 * 1024, cpuPercent: 0.5,
                commandPath: "/Applications/Parallels Desktop.app/Contents/Applications/Parallels Toolbox.app/Contents/Helpers/Helper"
            ),
            // App with external CLI worker linked solely by PPID ancestry
            300: SystemProcessRecord(
                pid: 300, ppid: 1, rssBytes: 120 * 1024 * 1024, cpuPercent: 4.0,
                commandPath: "/Applications/Xcode.app/Contents/MacOS/Xcode"
            ),
            301: SystemProcessRecord(
                pid: 301, ppid: 300, rssBytes: 500 * 1024 * 1024, cpuPercent: 250.0,
                commandPath: "/usr/bin/swift-frontend"
            ),
            302: SystemProcessRecord(
                pid: 302, ppid: 301, rssBytes: 100 * 1024 * 1024, cpuPercent: 50.0,
                commandPath: "/usr/bin/ld"
            )
        ]

        let apps = [
            ForegroundAppDescriptor(pid: 100, bundlePath: "/Applications/Parallels Desktop.app"),
            ForegroundAppDescriptor(pid: 150, bundlePath: "/Applications/Parallels Desktop.app/Contents/Applications/Parallels Toolbox.app"),
            ForegroundAppDescriptor(pid: 300, bundlePath: "/Applications/Xcode.app")
        ]

        let result = ProcessTreeAggregator.aggregate(
            apps: apps,
            snapshot: snapshot,
            windowCounts: [100: 1, 150: 0, 300: 3],
            maxCpuPercent: 1600.0
        )

        XCTAssertEqual(result[100]?.memoryBytes, (200 + 4096) * 1024 * 1024)
        XCTAssertEqual(result[100]?.cpuPercent ?? -1, 20.0, accuracy: 0.001)
        XCTAssertEqual(result[100]?.windowCount, 1)

        XCTAssertEqual(result[150]?.memoryBytes, (50 + 30) * 1024 * 1024)
        XCTAssertEqual(result[150]?.cpuPercent ?? -1, 1.5, accuracy: 0.001)

        XCTAssertEqual(result[300]?.memoryBytes, (120 + 500 + 100) * 1024 * 1024)
        XCTAssertEqual(result[300]?.cpuPercent ?? -1, 304.0, accuracy: 0.001)
        XCTAssertEqual(result[300]?.windowCount, 3)
    }

    func testAggregateHandlesDuplicateForegroundPidsAndPpidCyclesSafely() {
        let snapshot: [Int32: SystemProcessRecord] = [
            500: SystemProcessRecord(pid: 500, ppid: 1, rssBytes: 1024, cpuPercent: 1.0, commandPath: "/Applications/App.app/Contents/MacOS/App"),
            // Synthetic PPID cycle: 600 -> 601 -> 600
            600: SystemProcessRecord(pid: 600, ppid: 601, rssBytes: 2048, cpuPercent: 2.0, commandPath: "/usr/bin/a"),
            601: SystemProcessRecord(pid: 601, ppid: 600, rssBytes: 2048, cpuPercent: 2.0, commandPath: "/usr/bin/b")
        ]

        // Duplicate PID 500 must never trap Dictionary(uniqueKeysWithValues:)
        let apps = [
            ForegroundAppDescriptor(pid: 500, bundlePath: "/Applications/App.app"),
            ForegroundAppDescriptor(pid: 500, bundlePath: "/Applications/App.app")
        ]

        let result = ProcessTreeAggregator.aggregate(apps: apps, snapshot: snapshot, maxCpuPercent: 1200.0)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[500]?.memoryBytes, 1024)
    }

    func testTelemetryCalculatorClampsDynamicCoreCeilingAndFormatsUnits() {
        XCTAssertEqual(TelemetryCalculator.clampCpu(1150.0, maxPercent: 1600.0), 1150.0, accuracy: 0.001)
        XCTAssertEqual(TelemetryCalculator.clampCpu(2500.0, maxPercent: 1600.0), 1600.0, accuracy: 0.001)
        XCTAssertEqual(TelemetryCalculator.clampCpu(.nan, maxPercent: 800.0), 0.0, accuracy: 0.001)
        XCTAssertEqual(TelemetryCalculator.clampCpu(-5.0, maxPercent: 800.0), 0.0, accuracy: 0.001)

        XCTAssertEqual(TelemetryCalculator.formatMemory(nil), "-- MB")
        XCTAssertEqual(TelemetryCalculator.formatMemory(0), "-- MB")
        XCTAssertEqual(TelemetryCalculator.formatMemory(256 * 1024 * 1024), "256 MB")
        XCTAssertEqual(TelemetryCalculator.formatMemory(2 * 1024 * 1024 * 1024), "2.0 GB")

        XCTAssertEqual(TelemetryCalculator.formatCpu(nil), "--%")
        XCTAssertEqual(TelemetryCalculator.formatCpu(0.04), "< 0.1%")
        XCTAssertEqual(TelemetryCalculator.formatCpu(12.34), "12.3%")
        XCTAssertEqual(TelemetryCalculator.formatWindows(2, unit: "windows"), "2 windows")
    }
}
