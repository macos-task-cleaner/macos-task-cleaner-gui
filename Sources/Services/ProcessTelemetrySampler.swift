import Foundation
import AppKit
import CoreGraphics
import Darwin.libproc
import TaskCleanerCore

/// Real-time AppKit/CoreGraphics process telemetry sampler performing deep multi-process
/// and UID 0 hypervisor aggregation via `ProcessTreeAggregator`.
public final class ProcessTelemetrySampler: TelemetrySampling, @unchecked Sendable {
    public static let shared = ProcessTelemetrySampler()

    private struct CpuSample {
        let timestampNanos: UInt64
        let totalCpuNanos: UInt64
    }

    private let runner: SubprocessRunning
    private var previousCpuSamples: [Int32: CpuSample] = [:]
    private let lock = NSLock()

    public init(runner: SubprocessRunning = SubprocessRunner.shared) {
        self.runner = runner
    }

    /// Dynamic multi-core CPU ceiling matching the host machine's logical core count.
    private static var dynamicMaxCpuPercent: Double {
        max(100.0, Double(ProcessInfo.processInfo.processorCount) * 100.0)
    }

    /// Samples visible on-screen window counts for foreground GUI processes (layer 0, non-zero visible bounds).
    public func sampleWindowCounts() -> [Int32: Int] {
        var counts: [Int32: Int] = [:]
        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return counts
        }

        for win in windowList {
            guard let layer = win[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = win[kCGWindowOwnerPID as String] as? Int32 else {
                continue
            }
            if let alpha = win[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }
            if let boundsDict = win[kCGWindowBounds as String] as? NSDictionary,
               let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
               (rect.width <= 1.0 || rect.height <= 1.0) {
                continue
            }
            counts[pid, default: 0] += 1
        }
        return counts
    }

    /// Fallback single-PID `proc_pidinfo` sampler used only when `/bin/ps` snapshot is unavailable.
    public func sampleProcess(pid: Int32, windowCount: Int? = nil) -> AppTelemetry {
        var taskInfo = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.stride)
        let res = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, size)

        let memoryBytes: UInt64 = (res == size) ? taskInfo.pti_resident_size : 0
        let currentCpuNanos = (res == size) ? (taskInfo.pti_total_user + taskInfo.pti_total_system) : 0
        let nowNanos = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)

        var cpuPercent: Double = 0.0
        let maxCpu = Self.dynamicMaxCpuPercent

        lock.lock()
        if let previous = previousCpuSamples[pid],
           nowNanos > previous.timestampNanos,
           currentCpuNanos >= previous.totalCpuNanos {
            let deltaWall = Double(nowNanos - previous.timestampNanos)
            let deltaCpu = Double(currentCpuNanos - previous.totalCpuNanos)
            if deltaWall > 0 {
                cpuPercent = TelemetryCalculator.clampCpu((deltaCpu / deltaWall) * 100.0, maxPercent: maxCpu)
            }
        }
        previousCpuSamples[pid] = CpuSample(timestampNanos: nowNanos, totalCpuNanos: currentCpuNanos)
        lock.unlock()

        let windows = windowCount ?? sampleWindowCounts()[pid] ?? 0
        let composite = TelemetryCalculator.compositeScore(
            memoryBytes: memoryBytes,
            cpuPercent: cpuPercent,
            windowCount: windows
        )

        return AppTelemetry(
            pid: pid,
            memoryBytes: memoryBytes,
            cpuPercent: cpuPercent,
            windowCount: windows,
            compositeScore: composite
        )
    }

    /// Executes a system-wide `/bin/ps` snapshot with forced `LC_ALL=C` formatting.
    /// Captures full executable paths via `comm=` (inheriting setuid-root privileges to inspect
    /// UID 0 VM hypervisors such as `prl_vm_app`) and falls back to `proc_pidpath` only when needed.
    private func fetchSystemProcessSnapshot() -> (
        records: [Int32: SystemProcessRecord],
        fallbackPaths: [Int32: String]
    )? {
        let result = runner.run(
            executablePath: "/bin/ps",
            arguments: ["-ax", "-o", "pid=,ppid=,rss=,%cpu=,comm="],
            environment: SubprocessRunner.posixLocaleEnvironment(),
            timeout: 5.0
        )

        guard case .success(let output) = result,
              output.succeeded,
              let text = output.stdoutString else {
            return nil
        }

        let records = ProcessTreeAggregator.parsePsOutput(text)
        guard !records.isEmpty else { return nil }

        // Only invoke `proc_pidpath` when `ps comm=` did not yield an absolute path.
        var fallbackPaths: [Int32: String] = [:]
        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)

        for (pid, record) in records {
            if let cmd = record.commandPath, cmd.hasPrefix("/") {
                continue
            }
            let ret = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            if ret > 0 {
                fallbackPaths[pid] = String(cString: pathBuf)
            }
        }

        return (records, fallbackPaths)
    }

    /// Deeply aggregates memory, CPU, window count, and composite score for pre-resolved foreground apps.
    public func sampleBatch(apps: [ForegroundAppDescriptor]) -> [Int32: AppTelemetry] {
        guard !apps.isEmpty else { return [:] }
        let windows = sampleWindowCounts()
        let maxCpu = Self.dynamicMaxCpuPercent

        if let (records, fallbackPaths) = fetchSystemProcessSnapshot() {
            return ProcessTreeAggregator.aggregate(
                apps: apps,
                snapshot: records,
                fallbackPaths: fallbackPaths,
                windowCounts: windows,
                maxCpuPercent: maxCpu
            )
        }

        var results: [Int32: AppTelemetry] = [:]
        results.reserveCapacity(apps.count)
        for app in apps {
            results[app.pid] = sampleProcess(pid: app.pid, windowCount: windows[app.pid] ?? 0)
        }
        return results
    }

    /// Backward-compatible convenience overload accepting raw PIDs.
    public func sampleBatch(pids: [Int32]) -> [Int32: AppTelemetry] {
        let descriptors = pids.map { pid -> ForegroundAppDescriptor in
            let bundlePath = NSRunningApplication(processIdentifier: pid)?.bundleURL?.path
            return ForegroundAppDescriptor(pid: pid, bundlePath: bundlePath)
        }
        return sampleBatch(apps: descriptors)
    }

    public func pruneExitedProcesses(activePids: Set<Int32>) {
        lock.lock()
        defer { lock.unlock() }
        previousCpuSamples = previousCpuSamples.filter { activePids.contains($0.key) }
    }

    // MARK: - Native macOS System Memory Pressure Sampler (Zero Subprocess)

    /// Samples macOS kernel memory pressure level (`kern.memorystatus_vm_pressure_level`),
    /// system-wide memory free percentage (`kern.memorystatus_level`), VM page breakdown
    /// (`host_statistics64`), and swap usage (`vm.swapusage`).
    public func sampleSystemMemory() -> SystemMemorySnapshot {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let pageSize = UInt64(vm_kernel_page_size)

        var appBytes: UInt64 = 0
        var wiredBytes: UInt64 = 0
        var compressedBytes: UInt64 = 0

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let hostPort = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, hostPort) }

        let vmResult = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        if vmResult == KERN_SUCCESS {
            let internalPages = UInt64(vmStats.internal_page_count)
            let purgeablePages = UInt64(vmStats.purgeable_count)
            let appPages = internalPages >= purgeablePages ? (internalPages - purgeablePages) : 0
            appBytes = appPages &* pageSize
            wiredBytes = UInt64(vmStats.wire_count) &* pageSize
            compressedBytes = UInt64(vmStats.compressor_page_count) &* pageSize
        }

        var swapUsedBytes: UInt64 = 0
        var swapUsage = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.stride
        if sysctlbyname("vm.swapusage", &swapUsage, &swapSize, nil, 0) == 0 {
            swapUsedBytes = swapUsage.xsu_used
        }

        let rawPressureLevel = readSysctlInt32("kern.memorystatus_vm_pressure_level") ?? 1
        let pressureLevel = MemoryPressureLevel.fromKernelLevel(rawPressureLevel)

        let freePercent: Int
        if let kernelFreeLevel = readSysctlInt32("kern.memorystatus_level") {
            freePercent = Int(kernelFreeLevel)
        } else if totalBytes > 0 {
            let used = min(totalBytes, appBytes &+ wiredBytes &+ compressedBytes)
            freePercent = Int(((Double(totalBytes - used) / Double(totalBytes)) * 100.0).rounded())
        } else {
            freePercent = 100
        }

        return SystemMemorySnapshot(
            pressureLevel: pressureLevel,
            freePercent: freePercent,
            totalBytes: totalBytes,
            appBytes: appBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            swapUsedBytes: swapUsedBytes
        )
    }

    private func readSysctlInt32(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else {
            return nil
        }
        return value
    }

    // MARK: - Formatting Facade (delegates to TaskCleanerCore TelemetryCalculator)

    public static func formatMemory(_ bytes: UInt64?) -> String {
        TelemetryCalculator.formatMemory(bytes)
    }

    public static func formatCpu(_ percent: Double?) -> String {
        TelemetryCalculator.formatCpu(percent)
    }

    public static func formatWindows(_ count: Int?, unit: String = "窗口") -> String {
        TelemetryCalculator.formatWindows(count, unit: unit)
    }
}
