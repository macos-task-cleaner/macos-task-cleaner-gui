import Foundation
import AppKit
@_exported import TaskCleanerCore

extension ProcessSortableEntry {
    @MainActor
    public func localizedName(in i18n: I18n) -> String {
        AppDisplayNameResolver.shared.resolve(
            bundleId: bundle_id,
            fallback: name,
            language: i18n.currentLanguage
        )
    }

    public var appIcon: NSImage {
        AppIconCache.shared.icon(forPid: pid, bundleId: bundle_id)
    }
}

extension TerminalEmulator {
    public var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) != nil
    }

    public var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }
}
