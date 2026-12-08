import Foundation

/// Single row parsed from a system-wide `/bin/ps` process snapshot.
public struct SystemProcessRecord: Equatable, Sendable {
    public let pid: Int32
    public let ppid: Int32
    public let rssBytes: UInt64
    public let cpuPercent: Double
    public let commandPath: String?

    public init(
        pid: Int32,
        ppid: Int32,
        rssBytes: UInt64,
        cpuPercent: Double,
        commandPath: String? = nil
    ) {
        self.pid = pid
        self.ppid = ppid
        self.rssBytes = rssBytes
        self.cpuPercent = cpuPercent
        self.commandPath = commandPath
    }
}

/// Foreground GUI application descriptor passed into deep process-tree aggregation.
public struct ForegroundAppDescriptor: Equatable, Sendable {
    public let pid: Int32
    public let bundlePath: String?

    public init(pid: Int32, bundlePath: String? = nil) {
        self.pid = pid
        self.bundlePath = bundlePath
    }
}

/// Pure, testable deep multi-process & VM telemetry aggregator.
///
/// Associates all system processes (including UID 0 root helpers and hypervisor VMs)
/// with their owning foreground GUI application using:
/// 1. Direct foreground PID match
/// 2. Longest-prefix `.app` bundle directory ownership
/// 3. Memoized O(N) PPID process-hierarchy lineage walk with cycle protection
public enum ProcessTreeAggregator {
    /// Parses output from `/bin/ps -ax -o pid=,ppid=,rss=,%cpu=,comm=` (or with header).
    /// Handles both POSIX dot (`.`) and European comma (`,`) decimal separators in `%cpu`,
    /// and preserves spaces inside executable paths such as `/Applications/Parallels Desktop.app/...`.
    public static func parsePsOutput(_ output: String) -> [Int32: SystemProcessRecord] {
        var records: [Int32: SystemProcessRecord] = [:]

        output.enumerateLines { rawLine, _ in
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }

            guard let parsed = parsePsLine(trimmed) else { return }
            records[parsed.pid] = parsed
        }

        return records
    }

    /// Extracts the enclosing `.app` bundle directory path from an executable path.
    /// Requires `.app` to be a true path component boundary (followed by `/` or end of string)
    /// so bundle-like substrings such as `com.apple.foo` are never misclassified.
    public static func extractAppBundlePath(from executablePath: String) -> String? {
        guard !executablePath.isEmpty else { return nil }

        // Prefer the outermost `.app/` component only if there is no deeper helper `.app`?
        // Actually for foreground apps, their main executable lives inside `<App>.app/Contents/MacOS/...`,
        // so the first `.app/` boundary (or trailing `.app`) identifies the app bundle itself.
        if let range = executablePath.range(of: ".app/") {
            return String(executablePath[..<executablePath.index(range.upperBound, offsetBy: -1)])
        }
        if executablePath.hasSuffix(".app") {
            return executablePath
        }
        return nil
    }

    /// Aggregates physical RSS memory and CPU utilization across all system subprocesses
    /// belonging to each foreground application.
    public static func aggregate(
        apps: [ForegroundAppDescriptor],
        snapshot: [Int32: SystemProcessRecord],
        fallbackPaths: [Int32: String] = [:],
        windowCounts: [Int32: Int] = [:],
        maxCpuPercent: Double = 800.0
    ) -> [Int32: AppTelemetry] {
        // Deduplicate foreground apps safely so duplicate PIDs can never trap Dictionary init.
        var uniqueApps: [ForegroundAppDescriptor] = []
        uniqueApps.reserveCapacity(apps.count)
        var fgPids = Set<Int32>()
        fgPids.reserveCapacity(apps.count)

        for app in apps {
            if fgPids.insert(app.pid).inserted {
                uniqueApps.append(app)
            }
        }

        // Resolve canonical bundle prefix for each foreground app.
        struct BundleOwner {
            let pid: Int32
            let prefixWithSlash: String
        }

        var bundleOwners: [BundleOwner] = []
        bundleOwners.reserveCapacity(uniqueApps.count)

        for app in uniqueApps {
            var resolvedBundle = app.bundlePath
            if resolvedBundle == nil {
                let candidatePath = snapshot[app.pid]?.commandPath ?? fallbackPaths[app.pid]
                if let path = candidatePath {
                    resolvedBundle = extractAppBundlePath(from: path)
                }
            }
            if let bp = resolvedBundle, !bp.isEmpty {
                let normalized = bp.hasSuffix("/") ? bp : (bp + "/")
                bundleOwners.append(BundleOwner(pid: app.pid, prefixWithSlash: normalized))
            }
        }

        // Longest bundle path first so nested `.app` bundles attribute to the most specific app.
        bundleOwners.sort { lhs, rhs in
            if lhs.prefixWithSlash.count != rhs.prefixWithSlash.count {
                return lhs.prefixWithSlash.count > rhs.prefixWithSlash.count
            }
            return lhs.pid < rhs.pid
        }

        var memMap: [Int32: UInt64] = [:]
        var cpuMap: [Int32: Double] = [:]
        memMap.reserveCapacity(uniqueApps.count)
        cpuMap.reserveCapacity(uniqueApps.count)
        for app in uniqueApps {
            memMap[app.pid] = 0
            cpuMap[app.pid] = 0.0
        }

        // Memoized PPID ancestor lookup cache: `pid -> owning foreground pid (or nil)`.
        // Guarantees O(N) total traversal work across the entire system process table.
        var ancestorCache: [Int32: Int32?] = [:]
        ancestorCache.reserveCapacity(snapshot.count)

        func resolveAncestorApp(for pid: Int32) -> Int32? {
            if let cached = ancestorCache[pid] {
                return cached
            }

            var pathNodes: [Int32] = []
            var visited = Set<Int32>()
            var current = pid
            var resolved: Int32? = nil

            for _ in 0..<64 {
                if let cached = ancestorCache[current] {
                    resolved = cached
                    break
                }
                if !visited.insert(current).inserted {
                    break
                }
                pathNodes.append(current)

                guard let parent = snapshot[current]?.ppid, parent > 1 else {
                    break
                }
                if fgPids.contains(parent) {
                    resolved = parent
                    break
                }
                current = parent
            }

            for node in pathNodes {
                ancestorCache[node] = resolved
            }
            return resolved
        }

        for (procPid, entry) in snapshot {
            // 1. Direct foreground application process
            if fgPids.contains(procPid) {
                memMap[procPid, default: 0] &+= entry.rssBytes
                cpuMap[procPid, default: 0.0] += entry.cpuPercent
                continue
            }

            // 2. Application bundle directory ownership (penetrates UID 0 hypervisors via ps comm=)
            let effectivePath: String?
            if let cmd = entry.commandPath, cmd.hasPrefix("/") {
                effectivePath = cmd
            } else {
                effectivePath = fallbackPaths[procPid] ?? entry.commandPath
            }

            if let path = effectivePath, !bundleOwners.isEmpty {
                var matchedPid: Int32? = nil
                for owner in bundleOwners {
                    if path.hasPrefix(owner.prefixWithSlash) {
                        matchedPid = owner.pid
                        break
                    }
                }
                if let ownerPid = matchedPid {
                    memMap[ownerPid, default: 0] &+= entry.rssBytes
                    cpuMap[ownerPid, default: 0.0] += entry.cpuPercent
                    continue
                }
            }

            // 3. Process hierarchy PPID lineage
            if let ancestorPid = resolveAncestorApp(for: procPid) {
                memMap[ancestorPid, default: 0] &+= entry.rssBytes
                cpuMap[ancestorPid, default: 0.0] += entry.cpuPercent
            }
        }

        var results: [Int32: AppTelemetry] = [:]
        results.reserveCapacity(uniqueApps.count)
        for app in uniqueApps {
            let mem = memMap[app.pid] ?? 0
            let cpu = TelemetryCalculator.clampCpu(cpuMap[app.pid] ?? 0.0, maxPercent: maxCpuPercent)
            let win = max(0, windowCounts[app.pid] ?? 0)
            let score = TelemetryCalculator.compositeScore(
                memoryBytes: mem,
                cpuPercent: cpu,
                windowCount: win
            )
            results[app.pid] = AppTelemetry(
                pid: app.pid,
                memoryBytes: mem,
                cpuPercent: cpu,
                windowCount: win,
                compositeScore: score
            )
        }
        return results
    }

    // MARK: - Line Parser

    private static func parsePsLine(_ line: String) -> SystemProcessRecord? {
        var index = line.startIndex

        func nextToken() -> Substring? {
            while index < line.endIndex && line[index].isWhitespace {
                index = line.index(after: index)
            }
            guard index < line.endIndex else { return nil }
            let start = index
            while index < line.endIndex && !line[index].isWhitespace {
                index = line.index(after: index)
            }
            return line[start..<index]
        }

        guard let pidToken = nextToken(), let pid = Int32(pidToken),
              let ppidToken = nextToken(), let ppid = Int32(ppidToken),
              let rssToken = nextToken(), let rssKb = UInt64(rssToken),
              let cpuToken = nextToken() else {
            return nil
        }

        let normalizedCpu = cpuToken.contains(",")
            ? String(cpuToken).replacingOccurrences(of: ",", with: ".")
            : String(cpuToken)
        guard let cpu = Double(normalizedCpu), cpu.isFinite else {
            return nil
        }

        while index < line.endIndex && line[index].isWhitespace {
            index = line.index(after: index)
        }
        let commandPath: String? = index < line.endIndex
            ? String(line[index...]).trimmingCharacters(in: .whitespacesAndNewlines)
            : nil

        let (rssBytes, overflow) = rssKb.multipliedReportingOverflow(by: 1024)
        let safeRss = overflow ? UInt64.max : rssBytes

        return SystemProcessRecord(
            pid: pid,
            ppid: ppid,
            rssBytes: safeRss,
            cpuPercent: max(0.0, cpu),
            commandPath: (commandPath?.isEmpty == false) ? commandPath : nil
        )
    }
}
