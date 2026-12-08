import XCTest
@testable import TaskCleanerCore

final class ProcessSorterTests: XCTestCase {
    private func sampleTargets() -> [TargetAppEntry] {
        [
            TargetAppEntry(pid: 30, name: "Notes", bundle_id: "com.apple.Notes", is_alive: true, memory_bytes: 100, cpu_percent: 1.0, window_count: 1, composite_score: 5.0),
            TargetAppEntry(pid: 10, name: "Chrome", bundle_id: "com.google.Chrome", is_alive: true, memory_bytes: 900, cpu_percent: 4.0, window_count: 2, composite_score: 20.0),
            TargetAppEntry(pid: 20, name: "Xcode", bundle_id: "com.apple.dt.Xcode", is_alive: true, memory_bytes: 500, cpu_percent: 50.0, window_count: 5, composite_score: 45.0),
            // Same name & equal metrics as Notes to test deterministic PID tie-breaking
            TargetAppEntry(pid: 15, name: "Notes", bundle_id: "com.apple.Notes", is_alive: true, memory_bytes: 100, cpu_percent: 1.0, window_count: 1, composite_score: 5.0)
        ]
    }

    func testSortByCompositeMemoryCpuWindowsAndDefaultName() {
        let items = sampleTargets()

        XCTAssertEqual(ProcessSorter.sort(items, by: .composite).map(\.pid), [20, 10, 15, 30])
        XCTAssertEqual(ProcessSorter.sort(items, by: .memory).map(\.pid), [10, 20, 15, 30])
        XCTAssertEqual(ProcessSorter.sort(items, by: .cpu).map(\.pid), [20, 10, 15, 30])
        XCTAssertEqual(ProcessSorter.sort(items, by: .windows).map(\.pid), [20, 10, 15, 30])
        XCTAssertEqual(ProcessSorter.sort(items, by: .defaultName).map(\.pid), [10, 15, 30, 20])
    }

    func testDryRunSummaryEqualityIgnoresVolatileScanDurationButDetectsSemanticDiffs() {
        let target = TargetAppEntry(pid: 100, name: "Safari", bundle_id: "com.apple.Safari", is_alive: true)
        let s1 = DryRunSummary(
            scanned_total: 1, protected_count: 0, target_count: 1,
            scan_duration_ms: 12.4, config_source: "default",
            protected_apps: [], targets: [target]
        )
        let s2 = DryRunSummary(
            scanned_total: 1, protected_count: 0, target_count: 1,
            scan_duration_ms: 48.9, config_source: "default",
            protected_apps: [], targets: [target]
        )
        let s3 = DryRunSummary(
            scanned_total: 1, protected_count: 0, target_count: 1,
            scan_duration_ms: 12.4, config_source: "/Users/test/.config/mtc/config.toml",
            protected_apps: [], targets: [target]
        )

        XCTAssertEqual(s1, s2)
        XCTAssertNotEqual(s1, s3)
    }

    func testDryRunSummaryEnrichedAndDeduplication() {
        let target = TargetAppEntry(pid: 100, name: "Safari", bundle_id: "com.apple.Safari", is_alive: true, memory_bytes: 512)
        let protected = ProtectedAppEntry(
            pid: 200, name: "Finder", bundle_id: "com.apple.finder",
            tier: "L1", tier_id: "l1_core_os", rule: "com.apple.finder"
        )
        let summary = DryRunSummary(
            scanned_total: 2, protected_count: 1, target_count: 1,
            scan_duration_ms: 10.0, config_source: "default",
            protected_apps: [protected], targets: [target]
        )

        let telemetry: [Int32: AppTelemetry] = [
            100: AppTelemetry(pid: 100, memoryBytes: 0, cpuPercent: 2.5, windowCount: 2, compositeScore: 4.0),
            200: AppTelemetry(pid: 200, memoryBytes: 4096, cpuPercent: 0.2, windowCount: 1, compositeScore: 1.5)
        ]

        let enriched = summary.enriched(with: telemetry)
        // Preserves pre-existing fallback memory when telemetry reports 0
        XCTAssertEqual(enriched.targets.first?.memory_bytes, 512)
        XCTAssertEqual(enriched.targets.first?.cpu_percent, 2.5)
        XCTAssertEqual(enriched.protected_apps.first?.memory_bytes, 4096)
        XCTAssertEqual(summary.allUniquePids, [100, 200])
        XCTAssertEqual(summary.allUniqueBundleIds, ["com.apple.Safari", "com.apple.finder"])
    }
}
