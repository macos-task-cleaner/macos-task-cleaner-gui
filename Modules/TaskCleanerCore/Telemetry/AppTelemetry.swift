import Foundation

/// Aggregated resource telemetry snapshot for a foreground application.
public struct AppTelemetry: Equatable, Sendable {
    public let pid: Int32
    public var memoryBytes: UInt64
    public var cpuPercent: Double
    public var windowCount: Int
    public var compositeScore: Double

    public init(
        pid: Int32,
        memoryBytes: UInt64 = 0,
        cpuPercent: Double = 0.0,
        windowCount: Int = 0,
        compositeScore: Double = 0.0
    ) {
        self.pid = pid
        self.memoryBytes = memoryBytes
        self.cpuPercent = cpuPercent
        self.windowCount = windowCount
        self.compositeScore = compositeScore
    }
}

/// Single source of truth for telemetry score calculation, clamping, and human-readable formatting.
public enum TelemetryCalculator {
    /// Clamps CPU percentage to `[0, maxPercent]` and sanitizes non-finite floating-point inputs.
    public static func clampCpu(_ percent: Double, maxPercent: Double) -> Double {
        guard percent.isFinite else { return 0.0 }
        let upper = max(100.0, maxPercent.isFinite ? maxPercent : 800.0)
        return min(upper, max(0.0, percent))
    }

    /// Computes weighted composite resource impact score:
    /// - Memory weight 40% (100 MiB baseline unit)
    /// - CPU weight 40% (2.0 points per 1% CPU)
    /// - On-screen window weight 20% (5.0 points per visible window)
    public static func compositeScore(
        memoryBytes: UInt64,
        cpuPercent: Double,
        windowCount: Int
    ) -> Double {
        let safeCpu = cpuPercent.isFinite ? max(0.0, cpuPercent) : 0.0
        let safeWindows = max(0, windowCount)
        let memMB = Double(memoryBytes) / (1024.0 * 1024.0)
        return (memMB / 100.0) * 0.4
            + (safeCpu * 2.0) * 0.4
            + (Double(safeWindows) * 5.0) * 0.2
    }

    /// Formats physical resident memory in MiB or GiB.
    public static func formatMemory(_ bytes: UInt64?) -> String {
        guard let bytes = bytes, bytes > 0 else { return "-- MB" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.1f GB", mb / 1024.0)
        }
        return String(format: "%.0f MB", mb)
    }

    /// Formats CPU utilization percentage.
    public static func formatCpu(_ percent: Double?) -> String {
        guard let p = percent, p.isFinite else { return "--%" }
        if p < 0.1 {
            return "< 0.1%"
        }
        return String(format: "%.1f%%", p)
    }

    /// Formats on-screen window count with a localized unit label.
    public static func formatWindows(_ count: Int?, unit: String) -> String {
        let c = max(0, count ?? 0)
        return "\(c) \(unit)"
    }
}
