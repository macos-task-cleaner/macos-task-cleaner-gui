import SwiftUI
import AppKit

/// Standardized 22x22 application icon thumbnail with continuous squircle corner clip.
struct ProcessAppIconView: View {
    let icon: NSImage

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .frame(width: 22, height: 22)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }
}

/// Inline monospaced resource telemetry readout highlighting the active sort dimension.
struct ProcessTelemetryInlineView: View {
    let memoryBytes: UInt64?
    let cpuPercent: Double?
    let windowCount: Int?
    let sortMode: ProcessSortMode
    @ObservedObject var i18n: I18n

    var body: some View {
        HStack(spacing: 4) {
            Text(ProcessTelemetrySampler.formatMemory(memoryBytes))
                .foregroundStyle(sortMode == .memory ? Color(nsColor: .systemBlue).opacity(0.85) : Color.secondary.opacity(0.75))
                .fontWeight(sortMode == .memory ? .medium : .regular)

            Text("·")
                .foregroundStyle(Color.secondary.opacity(0.3))

            Text(ProcessTelemetrySampler.formatCpu(cpuPercent))
                .foregroundStyle(sortMode == .cpu ? Color(nsColor: .systemBlue).opacity(0.85) : Color.secondary.opacity(0.75))
                .fontWeight(sortMode == .cpu ? .medium : .regular)

            Text("·")
                .foregroundStyle(Color.secondary.opacity(0.3))

            let winUnit = (windowCount ?? 0) <= 1 ? i18n.t(.unit_window_singular) : i18n.t(.unit_windows)
            Text(ProcessTelemetrySampler.formatWindows(windowCount, unit: winUnit))
                .foregroundStyle(sortMode == .windows ? Color(nsColor: .systemBlue).opacity(0.85) : Color.secondary.opacity(0.75))
                .fontWeight(sortMode == .windows ? .medium : .regular)
        }
        .font(.system(size: 9, design: .monospaced))
        .lineLimit(1)
    }
}

/// Unified row shell enforcing identical 44pt trailing action symmetry, hover highlights,
/// RTL directional offsets, and consistent padding across target and protected rows.
private struct ProcessRowShell<
    TitleContent: View,
    PrimaryAction: View,
    OverflowMenuContent: View,
    ContextMenuContent: View
>: View {
    let icon: NSImage
    let bundleId: String
    let pid: Int
    let memoryBytes: UInt64?
    let cpuPercent: Double?
    let windowCount: Int?
    let tooltipText: String
    let sortMode: ProcessSortMode
    let showDetailedMetrics: Bool
    let showAppIdentifier: Bool
    let isDisabled: Bool
    @ObservedObject var i18n: I18n

    @ViewBuilder let titleContent: () -> TitleContent
    @ViewBuilder let primaryAction: () -> PrimaryAction
    @ViewBuilder let overflowMenu: () -> OverflowMenuContent
    @ViewBuilder let contextMenuItems: () -> ContextMenuContent

    @State private var isHovered: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            ProcessAppIconView(icon: icon)

            VStack(alignment: .leading, spacing: 1.5) {
                titleContent()

                if showAppIdentifier {
                    Text(bundleId.isEmpty ? "PID: \(pid)" : bundleId)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if showDetailedMetrics {
                    ProcessTelemetryInlineView(
                        memoryBytes: memoryBytes,
                        cpuPercent: cpuPercent,
                        windowCount: windowCount,
                        sortMode: sortMode,
                        i18n: i18n
                    )
                }
            }

            Spacer()

            HStack(spacing: 0) {
                primaryAction()

                Menu {
                    overflowMenu()
                } label: {
                    Image(nsImage: RowIconAssets.verticalEllipsis)
                        .frame(width: 14, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .help(i18n.t(.action_more_help))
                .frame(width: 18, height: 22)
                .offset(x: i18n.isRTL ? -3 : 3)
                .disabled(isDisabled)
            }
            .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.045) : Color.clear)
                .padding(.horizontal, 4)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .help(tooltipText)
        .contextMenu {
            contextMenuItems()
        }
    }
}

/// Interactive row for unexempted foreground applications scheduled for termination.
struct NativeTargetRow: View {
    let app: TargetAppEntry
    let sortMode: ProcessSortMode
    let showDetailedMetrics: Bool
    let showAppIdentifier: Bool
    let isWorking: Bool
    @ObservedObject var i18n: I18n
    let onTerminate: () -> Void
    let onWhitelist: () -> Void
    let onRevealInFinder: () -> Void
    let onCopyId: () -> Void
    let onCopyPid: () -> Void

    @State private var isTrashHovered: Bool = false

    var body: some View {
        ProcessRowShell(
            icon: app.appIcon,
            bundleId: app.bundle_id,
            pid: app.pid,
            memoryBytes: app.memory_bytes,
            cpuPercent: app.cpu_percent,
            windowCount: app.window_count,
            tooltipText: app.tooltipText,
            sortMode: sortMode,
            showDetailedMetrics: showDetailedMetrics,
            showAppIdentifier: showAppIdentifier,
            isDisabled: isWorking,
            i18n: i18n,
            titleContent: {
                Text(app.localizedName(in: i18n))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            },
            primaryAction: {
                Button(action: onTerminate) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isTrashHovered ? Color(nsColor: .systemRed).opacity(0.12) : Color.clear)

                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(isTrashHovered ? Color(nsColor: .systemRed) : Color.secondary)
                    }
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isTrashHovered = hovering
                }
                .help(i18n.t(.action_terminate_help))
                .disabled(isWorking)
            },
            overflowMenu: {
                Button(action: onWhitelist) {
                    Label(i18n.t(.action_add_whitelist), systemImage: "checkmark.shield")
                }

                Divider()

                Button(action: onRevealInFinder) {
                    Label(i18n.t(.action_reveal_in_finder), systemImage: "folder")
                }

                Divider()

                Button(action: onCopyId) {
                    Label(i18n.t(.action_copy_id), systemImage: "doc.on.doc")
                }
                Button(action: onCopyPid) {
                    Label(i18n.t(.action_copy_pid), systemImage: "number")
                }
            },
            contextMenuItems: {
                Button(action: onTerminate) {
                    Label(i18n.t(.action_terminate_app), systemImage: "trash")
                }
                Button(action: onWhitelist) {
                    Label(i18n.t(.action_add_whitelist), systemImage: "checkmark.shield")
                }

                Divider()

                Button(action: onRevealInFinder) {
                    Label(i18n.t(.action_reveal_in_finder), systemImage: "folder")
                }

                Divider()

                Button(action: onCopyId) {
                    Label(i18n.t(.action_copy_id), systemImage: "doc.on.doc")
                }
                Button(action: onCopyPid) {
                    Label(i18n.t(.action_copy_pid), systemImage: "number")
                }
            }
        )
    }
}

/// Interactive row for whitelisted/protected foreground applications across L1-L4 tiers.
struct NativeProtectedRow: View {
    let app: ProtectedAppEntry
    let sortMode: ProcessSortMode
    let showDetailedMetrics: Bool
    let showAppIdentifier: Bool
    let isWorking: Bool
    @ObservedObject var i18n: I18n
    let onRemove: () -> Void
    let onRevealInFinder: () -> Void
    let onCopyId: () -> Void
    let onCopyPid: () -> Void

    @State private var isRemoveHovered: Bool = false

    var body: some View {
        ProcessRowShell(
            icon: app.appIcon,
            bundleId: app.bundle_id,
            pid: app.pid,
            memoryBytes: app.memory_bytes,
            cpuPercent: app.cpu_percent,
            windowCount: app.window_count,
            tooltipText: app.tooltipText,
            sortMode: sortMode,
            showDetailedMetrics: showDetailedMetrics,
            showAppIdentifier: showAppIdentifier,
            isDisabled: isWorking,
            i18n: i18n,
            titleContent: {
                HStack(spacing: 5) {
                    Text(app.localizedName(in: i18n))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(i18n.localizeTier(app.tier, id: app.tier_id))
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(Color.secondary)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 0.5)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.06))
                        )
                }
            },
            primaryAction: {
                Button(action: onRemove) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isRemoveHovered ? Color(nsColor: .systemOrange).opacity(0.12) : Color.clear)

                        Image(systemName: "shield.slash")
                            .font(.system(size: 11))
                            .foregroundStyle(isRemoveHovered ? Color(nsColor: .systemOrange) : Color.secondary)
                    }
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isRemoveHovered = hovering
                }
                .help(i18n.t(.action_remove_whitelist))
                .disabled(isWorking)
            },
            overflowMenu: {
                Button(action: onRemove) {
                    Label(i18n.t(.action_remove_whitelist), systemImage: "shield.slash")
                }

                Divider()

                Button(action: onRevealInFinder) {
                    Label(i18n.t(.action_reveal_in_finder), systemImage: "folder")
                }

                Divider()

                Button(action: onCopyId) {
                    Label(i18n.t(.action_copy_id), systemImage: "doc.on.doc")
                }
                Button(action: onCopyPid) {
                    Label(i18n.t(.action_copy_pid), systemImage: "number")
                }
            },
            contextMenuItems: {
                Button(action: onRemove) {
                    Label(i18n.t(.action_remove_whitelist), systemImage: "shield.slash")
                }

                Divider()

                Button(action: onRevealInFinder) {
                    Label(i18n.t(.action_reveal_in_finder), systemImage: "folder")
                }

                Divider()

                Button(action: onCopyId) {
                    Label(i18n.t(.action_copy_id), systemImage: "doc.on.doc")
                }
                Button(action: onCopyPid) {
                    Label(i18n.t(.action_copy_pid), systemImage: "number")
                }
            }
        )
    }
}
