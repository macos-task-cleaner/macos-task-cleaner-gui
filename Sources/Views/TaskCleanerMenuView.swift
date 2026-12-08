import SwiftUI
import AppKit

/// Main menu bar popover panel composing modular header, onboarding banners, action card,
/// segmented switcher, lazy process list, and footer toolbar inside a rigid 310x460 frame.
public struct TaskCleanerMenuView: View {
    @ObservedObject public var viewModel: TaskCleanerViewModel
    @ObservedObject private var i18n: I18n
    @ObservedObject private var launchManager: LaunchAtLoginManager
    @ObservedObject private var shortcutManager: GlobalShortcutManager
    @ObservedObject private var accessibilityManager: AccessibilityManager

    @MainActor
    public init(
        viewModel: TaskCleanerViewModel,
        i18n: I18n? = nil,
        launchManager: LaunchAtLoginManager? = nil,
        shortcutManager: GlobalShortcutManager? = nil,
        accessibilityManager: AccessibilityManager? = nil
    ) {
        self.viewModel = viewModel
        self._i18n = ObservedObject(wrappedValue: i18n ?? .shared)
        self._launchManager = ObservedObject(wrappedValue: launchManager ?? .shared)
        self._shortcutManager = ObservedObject(wrappedValue: shortcutManager ?? .shared)
        self._accessibilityManager = ObservedObject(wrappedValue: accessibilityManager ?? .shared)
    }

    public var body: some View {
        let showAccessibilityBanner = accessibilityManager.shouldShowPrompt(isShortcutEnabled: shortcutManager.isEnabled)
        let listHeight = computeListHeight(
            showLaunchPrompt: launchManager.shouldShowPrompt,
            showAccessibilityPrompt: showAccessibilityBanner
        )

        ZStack(alignment: .top) {
            VisualEffectBackground(material: .popover, blendingMode: .behindWindow)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                HeaderBarView(viewModel: viewModel, i18n: i18n)

                if launchManager.shouldShowPrompt {
                    LaunchAtLoginPromptCard(launchManager: launchManager, i18n: i18n) {
                        viewModel.showTransientStatus(i18n.t(.status_launch_enabled), duration: 2.0)
                    }
                }

                if showAccessibilityBanner {
                    AccessibilityInlineBanner(accessibilityManager: accessibilityManager, i18n: i18n)
                }

                ActionSummaryCardView(viewModel: viewModel, i18n: i18n)

                SegmentedTabBarView(viewModel: viewModel, i18n: i18n)

                ProcessListView(viewModel: viewModel, i18n: i18n, listHeight: listHeight)

                FooterSettingsBarView(
                    viewModel: viewModel,
                    i18n: i18n,
                    launchManager: launchManager,
                    shortcutManager: shortcutManager,
                    accessibilityManager: accessibilityManager
                )
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .frame(width: 310, height: 460)
        .background(WindowAutoResizer(targetWidth: 310, isRTL: i18n.isRTL))
        .environment(\.layoutDirection, i18n.layoutDirection)
        .onAppear {
            viewModel.startLiveMonitoring()
            accessibilityManager.refreshStatus()
        }
        .onDisappear {
            viewModel.stopLiveMonitoring()
        }
    }

    /// Maintains rigid 460pt total popover geometry regardless of active onboarding banners.
    private func computeListHeight(showLaunchPrompt: Bool, showAccessibilityPrompt: Bool) -> CGFloat {
        var height: CGFloat = 230.0
        if showLaunchPrompt {
            height -= 65.0
        }
        if showAccessibilityPrompt {
            height -= 34.0
        }
        return height
    }
}
