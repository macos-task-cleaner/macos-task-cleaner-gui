import Foundation

/// Active list tab displayed in the main popover panel.
public enum CleanerTab: Int, CaseIterable, Identifiable, Sendable {
    case targets = 0
    case protected = 1
    case all = 2

    public var id: Int { rawValue }
}

/// Multi-dimensional sorting mode for foreground applications.
public enum ProcessSortMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case composite = "composite"
    case memory = "memory"
    case cpu = "cpu"
    case windows = "windows"
    case defaultName = "default"

    public var id: String { rawValue }
}

/// Unified sortable process entry contract shared by target and protected applications.
public protocol ProcessSortableEntry: Identifiable, Equatable, Sendable {
    var pid: Int { get }
    var name: String { get }
    var bundle_id: String { get }
    var memory_bytes: UInt64? { get set }
    var cpu_percent: Double? { get set }
    var window_count: Int? { get set }
    var composite_score: Double? { get set }
}

extension ProcessSortableEntry {
    /// Preferred persistent identifier for whitelist rules (bundle ID when available, else process name).
    public var effectiveIdentifier: String {
        !bundle_id.isEmpty ? bundle_id : name
    }

    /// Hover tooltip displaying bundle identifier and PID.
    public var tooltipText: String {
        bundle_id.isEmpty ? "PID: \(pid)" : "\(bundle_id) (PID: \(pid))"
    }

    /// Returns a copy enriched with live process telemetry while preserving fallback memory if telemetry reports 0.
    public func applying(telemetry: AppTelemetry) -> Self {
        var copy = self
        copy.memory_bytes = telemetry.memoryBytes > 0 ? telemetry.memoryBytes : memory_bytes
        copy.cpu_percent = telemetry.cpuPercent
        copy.window_count = telemetry.windowCount
        copy.composite_score = telemetry.compositeScore
        return copy
    }
}

/// Unexempted foreground application eligible for termination.
public struct TargetAppEntry: Codable, Identifiable, Equatable, Sendable, ProcessSortableEntry {
    public var id: Int { pid }
    public let pid: Int
    public let name: String
    public let bundle_id: String
    public let is_alive: Bool
    public var memory_bytes: UInt64?
    public var cpu_percent: Double?
    public var window_count: Int?
    public var composite_score: Double?

    public init(
        pid: Int,
        name: String,
        bundle_id: String,
        is_alive: Bool,
        memory_bytes: UInt64? = nil,
        cpu_percent: Double? = nil,
        window_count: Int? = nil,
        composite_score: Double? = nil
    ) {
        self.pid = pid
        self.name = name
        self.bundle_id = bundle_id
        self.is_alive = is_alive
        self.memory_bytes = memory_bytes
        self.cpu_percent = cpu_percent
        self.window_count = window_count
        self.composite_score = composite_score
    }
}

/// Foreground application protected by a whitelist defense tier (L1-L4 or CLI override).
public struct ProtectedAppEntry: Codable, Identifiable, Equatable, Sendable, ProcessSortableEntry {
    public var id: Int { pid }
    public let pid: Int
    public let name: String
    public let bundle_id: String
    public let tier: String
    public let tier_id: String?
    public let rule: String
    public var memory_bytes: UInt64?
    public var cpu_percent: Double?
    public var window_count: Int?
    public var composite_score: Double?

    public init(
        pid: Int,
        name: String,
        bundle_id: String,
        tier: String,
        tier_id: String?,
        rule: String,
        memory_bytes: UInt64? = nil,
        cpu_percent: Double? = nil,
        window_count: Int? = nil,
        composite_score: Double? = nil
    ) {
        self.pid = pid
        self.name = name
        self.bundle_id = bundle_id
        self.tier = tier
        self.tier_id = tier_id
        self.rule = rule
        self.memory_bytes = memory_bytes
        self.cpu_percent = cpu_percent
        self.window_count = window_count
        self.composite_score = composite_score
    }
}

/// Snapshot returned by `mtc --json --dry-run` and optionally enriched with live telemetry.
public struct DryRunSummary: Codable, Equatable, Sendable {
    public let scanned_total: Int
    public let protected_count: Int
    public let target_count: Int
    public let scan_duration_ms: Double
    public let config_source: String
    public let protected_apps: [ProtectedAppEntry]
    public let targets: [TargetAppEntry]

    public init(
        scanned_total: Int,
        protected_count: Int,
        target_count: Int,
        scan_duration_ms: Double,
        config_source: String,
        protected_apps: [ProtectedAppEntry],
        targets: [TargetAppEntry]
    ) {
        self.scanned_total = scanned_total
        self.protected_count = protected_count
        self.target_count = target_count
        self.scan_duration_ms = scan_duration_ms
        self.config_source = config_source
        self.protected_apps = protected_apps
        self.targets = targets
    }

    /// Intentionally excludes volatile `scan_duration_ms` so identical 2-second live polls
    /// do not trigger redundant SwiftUI view invalidations.
    public static func == (lhs: DryRunSummary, rhs: DryRunSummary) -> Bool {
        lhs.scanned_total == rhs.scanned_total
            && lhs.protected_count == rhs.protected_count
            && lhs.target_count == rhs.target_count
            && lhs.config_source == rhs.config_source
            && lhs.protected_apps == rhs.protected_apps
            && lhs.targets == rhs.targets
    }

    /// Unique set of PIDs present across both targets and protected apps, preserving order.
    public var allUniquePids: [Int32] {
        var seen = Set<Int32>()
        var result: [Int32] = []
        result.reserveCapacity(targets.count + protected_apps.count)
        for app in targets {
            let pid = Int32(app.pid)
            if seen.insert(pid).inserted {
                result.append(pid)
            }
        }
        for app in protected_apps {
            let pid = Int32(app.pid)
            if seen.insert(pid).inserted {
                result.append(pid)
            }
        }
        return result
    }

    /// Unique non-empty bundle identifiers across all discovered processes.
    public var allUniqueBundleIds: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for app in targets where !app.bundle_id.isEmpty {
            if seen.insert(app.bundle_id).inserted {
                result.append(app.bundle_id)
            }
        }
        for app in protected_apps where !app.bundle_id.isEmpty {
            if seen.insert(app.bundle_id).inserted {
                result.append(app.bundle_id)
            }
        }
        return result
    }

    /// Returns a new summary with live telemetry applied to all targets and protected apps.
    public func enriched(with telemetryMap: [Int32: AppTelemetry]) -> DryRunSummary {
        let enrichedTargets = targets.map { target -> TargetAppEntry in
            guard let telem = telemetryMap[Int32(target.pid)] else { return target }
            return target.applying(telemetry: telem)
        }
        let enrichedProtected = protected_apps.map { app -> ProtectedAppEntry in
            guard let telem = telemetryMap[Int32(app.pid)] else { return app }
            return app.applying(telemetry: telem)
        }
        return DryRunSummary(
            scanned_total: scanned_total,
            protected_count: protected_count,
            target_count: target_count,
            scan_duration_ms: scan_duration_ms,
            config_source: config_source,
            protected_apps: enrichedProtected,
            targets: enrichedTargets
        )
    }
}
