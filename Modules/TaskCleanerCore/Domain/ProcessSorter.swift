import Foundation

/// Deterministic multi-dimensional process sorting engine.
public enum ProcessSorter {
    /// Sorts any `ProcessSortableEntry` collection according to the active `ProcessSortMode`.
    /// Ties are resolved deterministically by localized display name and then ascending PID
    /// so rows never flicker between live polling ticks.
    public static func sort<T: ProcessSortableEntry>(_ entries: [T], by mode: ProcessSortMode) -> [T] {
        switch mode {
        case .composite:
            return entries.sorted { lhs, rhs in
                let s0 = lhs.composite_score ?? 0.0
                let s1 = rhs.composite_score ?? 0.0
                if abs(s0 - s1) > 0.001 {
                    return s0 > s1
                }
                return compareTieBreaker(lhs, rhs)
            }
        case .memory:
            return entries.sorted { lhs, rhs in
                let m0 = lhs.memory_bytes ?? 0
                let m1 = rhs.memory_bytes ?? 0
                if m0 != m1 {
                    return m0 > m1
                }
                return compareTieBreaker(lhs, rhs)
            }
        case .cpu:
            return entries.sorted { lhs, rhs in
                let c0 = lhs.cpu_percent ?? 0.0
                let c1 = rhs.cpu_percent ?? 0.0
                if abs(c0 - c1) > 0.05 {
                    return c0 > c1
                }
                return compareTieBreaker(lhs, rhs)
            }
        case .windows:
            return entries.sorted { lhs, rhs in
                let w0 = lhs.window_count ?? 0
                let w1 = rhs.window_count ?? 0
                if w0 != w1 {
                    return w0 > w1
                }
                return compareTieBreaker(lhs, rhs)
            }
        case .defaultName:
            return entries.sorted(by: compareTieBreaker)
        }
    }

    private static func compareTieBreaker<T: ProcessSortableEntry>(_ lhs: T, _ rhs: T) -> Bool {
        let nameOrder = lhs.name.localizedStandardCompare(rhs.name)
        if nameOrder != .orderedSame {
            return nameOrder == .orderedAscending
        }
        return lhs.pid < rhs.pid
    }
}
