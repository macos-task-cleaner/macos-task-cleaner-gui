import XCTest
@testable import TaskCleanerCore

final class SystemMemorySnapshotTests: XCTestCase {
    func testKernelPressureLevelMapping() {
        XCTAssertEqual(MemoryPressureLevel.fromKernelLevel(0), .normal)
        XCTAssertEqual(MemoryPressureLevel.fromKernelLevel(1), .normal)
        XCTAssertEqual(MemoryPressureLevel.fromKernelLevel(2), .warning)
        XCTAssertEqual(MemoryPressureLevel.fromKernelLevel(3), .warning)
        XCTAssertEqual(MemoryPressureLevel.fromKernelLevel(4), .critical)
        XCTAssertEqual(MemoryPressureLevel.fromKernelLevel(8), .critical)
    }

    func testSnapshotClampsFreeAndComputesPressurePercent() {
        let normal = SystemMemorySnapshot(
            pressureLevel: .normal,
            freePercent: 61,
            totalBytes: 16 * 1024 * 1024 * 1024,
            appBytes: 5 * 1024 * 1024 * 1024,
            wiredBytes: 2 * 1024 * 1024 * 1024,
            compressedBytes: 3 * 1024 * 1024 * 1024,
            swapUsedBytes: 1 * 1024 * 1024 * 1024
        )
        XCTAssertEqual(normal.freePercent, 61)
        XCTAssertEqual(normal.pressurePercent, 39)
        XCTAssertEqual(normal.pressureFraction, 0.39, accuracy: 0.0001)
        XCTAssertEqual(normal.usedBytes, 10 * 1024 * 1024 * 1024)

        let overBounds = SystemMemorySnapshot(
            pressureLevel: .critical,
            freePercent: -15,
            totalBytes: 8 * 1024 * 1024 * 1024,
            appBytes: 6 * 1024 * 1024 * 1024,
            wiredBytes: 4 * 1024 * 1024 * 1024,
            compressedBytes: 2 * 1024 * 1024 * 1024,
            swapUsedBytes: 0
        )
        XCTAssertEqual(overBounds.freePercent, 0)
        XCTAssertEqual(overBounds.pressurePercent, 100)
        XCTAssertEqual(overBounds.usedBytes, 8 * 1024 * 1024 * 1024)
    }

    func testFormatPressurePercent() {
        XCTAssertEqual(TelemetryCalculator.formatPressurePercent(nil), "--%")
        XCTAssertEqual(TelemetryCalculator.formatPressurePercent(-5), "0%")
        XCTAssertEqual(TelemetryCalculator.formatPressurePercent(39), "39%")
        XCTAssertEqual(TelemetryCalculator.formatPressurePercent(140), "100%")
    }

    func testFormatUsedOverTotal() {
        let gib: UInt64 = 1024 * 1024 * 1024
        XCTAssertEqual(
            TelemetryCalculator.formatUsedOverTotal(usedBytes: 12 * gib, totalBytes: 16 * gib),
            "12.0 / 16 GB"
        )
        XCTAssertEqual(
            TelemetryCalculator.formatUsedOverTotal(usedBytes: 0, totalBytes: 0),
            "-- / -- GB"
        )
    }
}
