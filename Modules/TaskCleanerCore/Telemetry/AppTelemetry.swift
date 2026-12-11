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

    /// Formats memory pressure percentage (e.g. `39%`).
    public static func formatPressurePercent(_ percent: Int?) -> String {
        guard let percent else { return "--%" }
        return "\(min(100, max(0, percent)))%"
    }

    /// Formats compact used/total physical memory (e.g. `11.7 / 16 GB`).
    public static func formatUsedOverTotal(usedBytes: UInt64, totalBytes: UInt64) -> String {
        guard totalBytes > 0 else { return "-- / -- GB" }
        let gib = 1024.0 * 1024.0 * 1024.0
        let usedGB = Double(usedBytes) / gib
        let totalGB = Double(totalBytes) / gib
        let totalStr = abs(totalGB.rounded() - totalGB) < 0.05
            ? String(format: "%.0f", totalGB.rounded())
            : String(format: "%.1f", totalGB)
        return String(format: "%.1f / %@ GB", usedGB, totalStr)
    }
}

/// macOS kernel VM memory pressure level mapped from `kern.memorystatus_vm_pressure_level`.
public enum MemoryPressureLevel: Int, Equatable, Sendable {
    case normal = 1
    case warning = 2
    case critical = 4

    /// Resolves kernel `kern.memorystatus_vm_pressure_level` (1 = normal, 2 = warning, 4 = critical).
    public static func fromKernelLevel(_ rawLevel: Int32) -> MemoryPressureLevel {
        switch rawLevel {
        case 4...: return .critical
        case 2...3: return .warning
        default: return .normal
        }
    }
}

/// System-wide macOS memory pressure and usage snapshot aligned with Activity Monitor semantics.
public struct SystemMemorySnapshot: Equatable, Sendable {
    public let pressureLevel: MemoryPressureLevel
    public let pressurePercent: Int
    public let freePercent: Int
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let appBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    public let swapUsedBytes: UInt64

    public init(
        pressureLevel: MemoryPressureLevel,
        freePercent: Int,
        totalBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        swapUsedBytes: UInt64
    ) {
        let clampedFree = min(100, max(0, freePercent))
        self.pressureLevel = pressureLevel
        self.freePercent = clampedFree
        self.pressurePercent = 100 - clampedFree
        self.totalBytes = totalBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        let rawUsed = appBytes &+ wiredBytes &+ compressedBytes
        self.usedBytes = totalBytes > 0 ? min(totalBytes, rawUsed) : rawUsed
        self.swapUsedBytes = swapUsedBytes
    }

    /// Clamped `[0.0, 1.0]` pressure ratio for bar rendering.
    public var pressureFraction: Double {
        Double(pressurePercent) / 100.0
    }
}
