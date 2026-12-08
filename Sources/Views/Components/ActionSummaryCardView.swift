import SwiftUI
import AppKit

/// Constant-height primary action card with in-place status feedback and clean-mode split chevron menu.
struct ActionSummaryCardView: View {
    @ObservedObject var viewModel: TaskCleanerViewModel
    @ObservedObject var i18n: I18n

    @State private var isHoveringCleanMode: Bool = false

    var body: some View {
        let targetCount = viewModel.summary?.target_count ?? 0
        let hasTargets = targetCount > 0

        SystemCard(cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(hasTargets ? i18n.format(.targets_count, targetCount) : i18n.t(.all_protected_title))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)

                        if let msg = viewModel.statusMessage {
                            Text(msg)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color(nsColor: .systemBlue))
                                .lineLimit(1)
                        } else {
                            Text(hasTargets ? i18n.t(.targets_desc) : i18n.t(.all_protected_desc))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    SystemBadge(
                        hasTargets ? i18n.t(.badge_pending) : i18n.t(.badge_protected),
                        color: hasTargets ? Color(nsColor: .systemBlue) : .secondary
                    )
                }

                HStack(spacing: 4) {
                    if hasTargets {
                        Button(action: {
                            viewModel.cleanAll()
                        }) {
                            HStack(spacing: 6) {
                                Spacer()
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11.5, weight: .medium))
                                Text(i18n.t(.btn_terminate))
                                    .font(.system(size: 12, weight: .semibold))
                                Spacer()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(nsColor: .systemBlue))
                        .controlSize(.regular)
                        .disabled(viewModel.isMutating)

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
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(isHoveringCleanMode ? Color.primary : Color.secondary)
                                .frame(width: 22, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.primary.opacity(isHoveringCleanMode ? 0.12 : 0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                                )
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .frame(width: 24, height: 24)
                        .onHover { hovering in
                            isHoveringCleanMode = hovering
                        }
                        .disabled(viewModel.isMutating)
                        .help(i18n.t(.clean_mode_options))
                    } else {
                        Button(action: {}) {
                            HStack(spacing: 6) {
                                Spacer()
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 11.5, weight: .medium))
                                Text(i18n.t(.btn_ready))
                                    .font(.system(size: 12, weight: .semibold))
                                Spacer()
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .disabled(true)
                    }
                }
            }
            .padding(11)
        }
    }
}
