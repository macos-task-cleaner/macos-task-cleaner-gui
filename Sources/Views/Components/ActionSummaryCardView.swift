import SwiftUI
import AppKit
import TaskCleanerCore

/// Compact constant-height bar combining macOS native memory pressure telemetry
/// with a unified split clean action button.
struct ActionSummaryCardView: View {
    @ObservedObject var viewModel: TaskCleanerViewModel
    @ObservedObject var i18n: I18n
    @Environment(\.colorScheme) private var colorScheme

    @State private var isHoveringClean: Bool = false
    @State private var isHoveringCleanMode: Bool = false

    var body: some View {
        let targetCount = viewModel.summary?.target_count ?? 0
        let hasTargets = targetCount > 0
        let snapshot = viewModel.memorySnapshot
        let pressureColor = color(for: snapshot?.pressureLevel ?? .normal)

        SystemCard(cornerRadius: 10) {
            HStack(alignment: .center, spacing: 10) {
                memoryPressureSection(snapshot: snapshot, pressureColor: pressureColor)

                cleanActionSection(hasTargets: hasTargets)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
    }

    private func memoryPressureSection(
        snapshot: SystemMemorySnapshot?,
        pressureColor: Color
    ) -> some View {
        let fraction = snapshot?.pressureFraction ?? 0.0

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle()
                    .fill(pressureColor)
                    .frame(width: 6, height: 6)

                Text("内存压力")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(levelLabel(for: snapshot?.pressureLevel ?? .normal))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(pressureColor)

                Spacer(minLength: 4)

                Text(TelemetryCalculator.formatPressurePercent(snapshot?.pressurePercent))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
            }
            .frame(height: 14)

            ZStack(alignment: .leading) {
                if let msg = viewModel.statusMessage {
                    Text(msg)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color(nsColor: .systemBlue))
                        .lineLimit(1)
                } else {
                    GeometryReader { geo in
                        let barWidth = max(0, geo.size.width * CGFloat(min(1.0, max(0.0, fraction))))
                        ZStack(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(0.10))

                            Capsule(style: .continuous)
                                .fill(pressureColor)
                                .frame(width: barWidth)
                                .animation(.easeOut(duration: 0.25), value: fraction)
                        }
                    }
                    .frame(height: 5)
                }
            }
            .frame(height: 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(memoryTooltip(for: snapshot))
    }

    @ViewBuilder
    private func cleanActionSection(hasTargets: Bool) -> some View {
        let isDark = colorScheme == .dark

        if hasTargets {
            HStack(spacing: 0) {
                Button(action: {
                    viewModel.cleanAll()
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(i18n.t(.btn_terminate))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(isDark ? Color.white.opacity(0.95) : Color.primary)
                    .padding(.leading, 10)
                    .padding(.trailing, 8)
                    .frame(height: 26)
                    .background(Color.white.opacity(isHoveringClean ? (isDark ? 0.10 : 0.35) : 0.0))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isHoveringClean = hovering
                }
                .disabled(viewModel.isMutating)

                Rectangle()
                    .fill(isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.10))
                    .frame(width: 0.5, height: 13)

                Menu {
                    Button(action: { viewModel.cleanAll(force: false, purge: false) }) {
                        Label(i18n.t(.clean_mode_normal), systemImage: "stop.circle")
                    }
                    Button(action: { viewModel.cleanAll(force: true, purge: false) }) {
                        Label(i18n.t(.clean_mode_force), systemImage: "xmark.octagon")
                    }
                    Divider()
                    Button(action: { viewModel.cleanAll(force: false, purge: true) }) {
                        Label(i18n.t(.clean_mode_purge), systemImage: "memorychip")
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(isDark ? Color.white.opacity(0.78) : Color.secondary)
                        .frame(width: 20, height: 26)
                        .background(Color.white.opacity(isHoveringCleanMode ? (isDark ? 0.12 : 0.35) : 0.0))
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 20, height: 26)
                .onHover { hovering in
                    isHoveringCleanMode = hovering
                }
                .disabled(viewModel.isMutating)
                .help(i18n.t(.clean_mode_options))
            }
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.20), Color.white.opacity(0.12)]
                                : [Color.white.opacity(0.95), Color.white.opacity(0.80)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.32), Color.white.opacity(0.12)]
                                : [Color.black.opacity(0.08), Color.black.opacity(0.14)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
            )
            .shadow(color: Color.black.opacity(isDark ? 0.25 : 0.06), radius: 1.5, x: 0, y: 0.5)
            .opacity(viewModel.isMutating ? 0.55 : 1.0)
            .fixedSize()
        } else {
            HStack(spacing: 4) {
                Image(systemName: "checkmark")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(i18n.t(.btn_ready))
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
            .fixedSize()
        }
    }

    private func color(for level: MemoryPressureLevel) -> Color {
        switch level {
        case .normal: return Color(nsColor: .systemGreen)
        case .warning: return Color(nsColor: .systemOrange)
        case .critical: return Color(nsColor: .systemRed)
        }
    }

    private func levelLabel(for level: MemoryPressureLevel) -> String {
        switch level {
        case .normal: return "正常"
        case .warning: return "警告"
        case .critical: return "严重"
        }
    }

    private func memoryTooltip(for snapshot: SystemMemorySnapshot?) -> String {
        guard let s = snapshot else { return "内存压力采样中..." }
        let used = TelemetryCalculator.formatMemory(s.usedBytes)
        let total = TelemetryCalculator.formatMemory(s.totalBytes)
        let app = TelemetryCalculator.formatMemory(s.appBytes)
        let wired = TelemetryCalculator.formatMemory(s.wiredBytes)
        let compressed = TelemetryCalculator.formatMemory(s.compressedBytes)
        let swap = s.swapUsedBytes > 0 ? TelemetryCalculator.formatMemory(s.swapUsedBytes) : "0 MB"
        return "内存压力 \(s.pressurePercent)%（\(levelLabel(for: s.pressureLevel))）\n已用 \(used) / \(total)\n应用 \(app) · 联动 \(wired) · 压缩 \(compressed) · Swap \(swap)"
    }
}
