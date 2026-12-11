import SwiftUI
import AppKit

/// Three-way segmented tab switcher (To Clean / Protected / All Active) with frosted white glass highlight pill.
struct SegmentedTabBarView: View {
    @ObservedObject var viewModel: TaskCleanerViewModel
    @ObservedObject var i18n: I18n
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 3) {
            segmentTabButton(
                title: i18n.t(.tab_targets),
                count: viewModel.summary?.target_count ?? 0,
                tab: .targets
            )

            segmentTabButton(
                title: i18n.t(.tab_protected),
                count: viewModel.summary?.protected_count ?? 0,
                tab: .protected
            )

            segmentTabButton(
                title: i18n.t(.tab_all),
                count: viewModel.summary?.scanned_total ?? 0,
                tab: .all
            )
        }
        .padding(2.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .quaternaryLabelColor))
        )
        .disabled(viewModel.isMutating)
    }

    private func segmentTabButton(title: String, count: Int, tab: CleanerTab) -> some View {
        let isSelected = viewModel.selectedTab == tab
        let isDark = colorScheme == .dark
        let selectedForeground: Color = isDark ? Color.white.opacity(0.95) : Color.primary
        let selectedBadgeFill: Color = isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.07)

        return Button(action: {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                viewModel.selectedTab = tab
            }
        }) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))

                Text("\(count)")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule()
                            .fill(isSelected ? selectedBadgeFill : Color.primary.opacity(0.07))
                    )
            }
            .foregroundStyle(isSelected ? selectedForeground : Color.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 25)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: isDark
                                        ? [Color.white.opacity(0.20), Color.white.opacity(0.12)]
                                        : [Color.white.opacity(0.96), Color.white.opacity(0.84)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: isDark
                                                ? [Color.white.opacity(0.30), Color.white.opacity(0.10)]
                                                : [Color.black.opacity(0.06), Color.black.opacity(0.10)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 0.5
                                    )
                            )
                            .shadow(color: Color.black.opacity(isDark ? 0.22 : 0.08), radius: 1.5, x: 0, y: 0.5)
                    } else {
                        Color.clear
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
