import SwiftUI
import AppKit

/// Fixed-height scrollable process list backed by `LazyVStack` to minimize popover launch memory and latency.
struct ProcessListView: View {
    @ObservedObject var viewModel: TaskCleanerViewModel
    @ObservedObject var i18n: I18n
    let listHeight: CGFloat

    var body: some View {
        SystemCard(cornerRadius: 10) {
            ScrollView(.vertical, showsIndicators: true) {
                switch viewModel.selectedTab {
                case .targets:
                    targetAppsList(minHeight: listHeight)
                case .protected:
                    protectedAppsList(minHeight: listHeight)
                case .all:
                    allAppsList(minHeight: listHeight)
                }
            }
            .frame(height: listHeight)
        }
    }

    @ViewBuilder
    private func makeTargetRow(for app: TargetAppEntry) -> some View {
        NativeTargetRow(
            app: app,
            sortMode: viewModel.sortMode,
            showDetailedMetrics: viewModel.showDetailedMetrics,
            showAppIdentifier: viewModel.showAppIdentifier,
            isWorking: viewModel.isMutating,
            i18n: i18n,
            onTerminate: { viewModel.terminateTarget(app) },
            onWhitelist: { viewModel.whitelistApp(app) },
            onRevealInFinder: { viewModel.revealInFinder(pid: app.pid) },
            onCopyId: { viewModel.copyToClipboard(text: app.effectiveIdentifier, label: i18n.t(.status_copied)) },
            onCopyPid: { viewModel.copyToClipboard(text: "\(app.pid)", label: i18n.t(.status_copied)) }
        )
    }

    @ViewBuilder
    private func makeProtectedRow(for app: ProtectedAppEntry) -> some View {
        NativeProtectedRow(
            app: app,
            sortMode: viewModel.sortMode,
            showDetailedMetrics: viewModel.showDetailedMetrics,
            showAppIdentifier: viewModel.showAppIdentifier,
            isWorking: viewModel.isMutating,
            i18n: i18n,
            onRemove: { viewModel.unprotectApp(app) },
            onRevealInFinder: { viewModel.revealInFinder(pid: app.pid) },
            onCopyId: { viewModel.copyToClipboard(text: app.effectiveIdentifier, label: i18n.t(.status_copied)) },
            onCopyPid: { viewModel.copyToClipboard(text: "\(app.pid)", label: i18n.t(.status_copied)) }
        )
    }

    private func targetAppsList(minHeight: CGFloat) -> some View {
        let targets = viewModel.sortedTargets
        let lastTargetPid = targets.last?.pid

        return LazyVStack(spacing: 0) {
            if targets.isEmpty {
                emptyTargetsState(minHeight: minHeight)
            } else {
                ForEach(targets) { app in
                    makeTargetRow(for: app)

                    if app.pid != lastTargetPid {
                        Divider()
                            .opacity(0.35)
                            .padding(.leading, 40)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func emptyTargetsState(minHeight: CGFloat) -> some View {
        VStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color(nsColor: .systemBlue))

            Text(i18n.t(.empty_targets_title))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary)

            Text(i18n.t(.empty_targets_subtitle))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            Button(action: {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    viewModel.selectedTab = .all
                }
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(i18n.format(.btn_view_all, viewModel.summary?.scanned_total ?? 0))
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                )
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .padding(.vertical, 8)
    }

    private func protectedAppsList(minHeight: CGFloat) -> some View {
        let protectedList = viewModel.sortedProtected
        let lastProtectedPid = protectedList.last?.pid

        return LazyVStack(spacing: 0) {
            if protectedList.isEmpty {
                Text(i18n.t(.empty_protected))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: minHeight)
                    .padding(.vertical, 16)
            } else {
                ForEach(protectedList) { app in
                    makeProtectedRow(for: app)

                    if app.pid != lastProtectedPid {
                        Divider()
                            .opacity(0.35)
                            .padding(.leading, 38)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func allAppsList(minHeight: CGFloat) -> some View {
        let targets = viewModel.sortedTargets
        let protectedList = viewModel.sortedProtected
        let lastTargetPid = targets.last?.pid
        let lastProtectedPid = protectedList.last?.pid

        return LazyVStack(spacing: 0) {
            if targets.isEmpty && protectedList.isEmpty {
                Text(i18n.t(.empty_all))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: minHeight)
                    .padding(.vertical, 16)
            } else {
                if !targets.isEmpty {
                    sectionHeader(i18n.t(.group_targets))

                    ForEach(targets) { app in
                        makeTargetRow(for: app)

                        if app.pid != lastTargetPid {
                            Divider()
                                .opacity(0.35)
                                .padding(.leading, 40)
                        }
                    }

                    if !protectedList.isEmpty {
                        Divider()
                            .opacity(0.6)
                            .padding(.vertical, 6)
                    }
                }

                if !protectedList.isEmpty {
                    sectionHeader(i18n.t(.group_protected))

                    ForEach(protectedList) { app in
                        makeProtectedRow(for: app)

                        if app.pid != lastProtectedPid {
                            Divider()
                                .opacity(0.35)
                                .padding(.leading, 38)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}
