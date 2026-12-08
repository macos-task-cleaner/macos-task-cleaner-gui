import SwiftUI
import AppKit

/// Shared sort mode & display option menu items reused by both header quick-sort menu and footer settings menu.
struct SortAndDisplayMenuContent: View {
    @ObservedObject var viewModel: TaskCleanerViewModel
    @ObservedObject var i18n: I18n
    let includeSortButtonToggle: Bool
    let animateChanges: Bool

    var body: some View {
        ForEach(ProcessSortMode.allCases) { mode in
            Button(action: {
                if animateChanges {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        viewModel.sortMode = mode
                    }
                } else {
                    viewModel.sortMode = mode
                }
            }) {
                if viewModel.sortMode == mode {
                    Text("\(mode.localizedName(in: i18n))  ✓")
                } else {
                    Text(mode.localizedName(in: i18n))
                }
            }
        }

        Divider()

        Button(action: {
            if animateChanges {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showDetailedMetrics.toggle()
                }
            } else {
                viewModel.showDetailedMetrics.toggle()
            }
        }) {
            if viewModel.showDetailedMetrics {
                Text("\(i18n.t(.menu_show_detailed_metrics))  ✓")
            } else {
                Text(i18n.t(.menu_show_detailed_metrics))
            }
        }

        Button(action: {
            if animateChanges {
                withAnimation(.easeInOut(duration: 0.15)) {
                    viewModel.showAppIdentifier.toggle()
                }
            } else {
                viewModel.showAppIdentifier.toggle()
            }
        }) {
            if viewModel.showAppIdentifier {
                Text("\(i18n.t(.menu_show_app_identifier))  ✓")
            } else {
                Text(i18n.t(.menu_show_app_identifier))
            }
        }

        if includeSortButtonToggle {
            Divider()

            Button(action: {
                viewModel.showSortButton.toggle()
            }) {
                if viewModel.showSortButton {
                    Text("\(i18n.t(.menu_show_sort_button))  ✓")
                } else {
                    Text(i18n.t(.menu_show_sort_button))
                }
            }
        }
    }
}

/// Rigid 24pt header bar with running count badge, optional quick-sort menu, and centered spinning refresh control.
struct HeaderBarView: View {
    @ObservedObject var viewModel: TaskCleanerViewModel
    @ObservedObject var i18n: I18n

    @State private var isHoveringRefresh: Bool = false
    @State private var isHoveringSort: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Text("Task Cleaner")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            if let summary = viewModel.summary {
                SystemBadge(i18n.format(.header_running, summary.scanned_total), color: .secondary)
            }

            Spacer()

            if viewModel.showSortButton {
                sortMenuButton
            }

            Button(action: {
                viewModel.refresh()
            }) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHoveringRefresh ? Color.primary.opacity(0.07) : Color.clear)

                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isHoveringRefresh ? Color.primary : Color.secondary)
                        .rotationEffect(.degrees(viewModel.isWorking ? 360 : 0))
                        .animation(
                            viewModel.isWorking
                                ? .linear(duration: 0.7).repeatForever(autoreverses: false)
                                : .default,
                            value: viewModel.isWorking
                        )
                }
                .frame(width: 24, height: 24, alignment: .center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHoveringRefresh = hovering
            }
            .help(i18n.t(.header_refresh_help))
        }
        .frame(height: 24)
    }

    private var sortMenuButton: some View {
        Menu {
            SortAndDisplayMenuContent(
                viewModel: viewModel,
                i18n: i18n,
                includeSortButtonToggle: false,
                animateChanges: true
            )
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        viewModel.sortMode != .defaultName
                            ? Color(nsColor: .systemBlue).opacity(isHoveringSort ? 0.14 : 0.08)
                            : (isHoveringSort ? Color.primary.opacity(0.07) : Color.clear)
                    )
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(
                        viewModel.sortMode != .defaultName
                            ? Color(nsColor: .systemBlue).opacity(0.85)
                            : (isHoveringSort ? Color.primary : Color.secondary)
                    )
            }
            .frame(width: 24, height: 24, alignment: .center)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .onHover { hovering in
            isHoveringSort = hovering
        }
        .help("\(i18n.t(.sort_by)): \(viewModel.sortMode.localizedName(in: i18n))")
    }
}
