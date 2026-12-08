import Foundation
import SwiftUI
import ServiceManagement
import TaskCleanerCore

/// Modern macOS 13+ `SMAppService` launch-at-login coordinator with live status synchronization.
@MainActor
public final class LaunchAtLoginManager: ObservableObject {
    public static let shared = LaunchAtLoginManager()

    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var requiresApproval: Bool = false
    @Published public var shouldShowPrompt: Bool = false

    private let preferences: TaskCleanerPreferences

    public init(preferences: TaskCleanerPreferences = TaskCleanerPreferences()) {
        self.preferences = preferences
        let status = SMAppService.mainApp.status
        self.isEnabled = (status == .enabled)
        self.requiresApproval = (status == .requiresApproval)
        let hasPrompted = preferences.hasPromptedLaunchAtLogin
        self.shouldShowPrompt = !hasPrompted && !self.isEnabled
    }

    /// Synchronizes state with macOS System Settings > General > Login Items.
    public func refreshStatus() {
        let status = SMAppService.mainApp.status
        let enabled = (status == .enabled)
        let approvalNeeded = (status == .requiresApproval)
        if self.isEnabled != enabled {
            self.isEnabled = enabled
        }
        if self.requiresApproval != approvalNeeded {
            self.requiresApproval = approvalNeeded
        }
        if enabled && self.shouldShowPrompt {
            self.shouldShowPrompt = false
        }
    }

    public func enableFromPrompt() {
        setLaunchAtLogin(true)
        dismissPrompt()
    }

    public func dismissPrompt() {
        preferences.hasPromptedLaunchAtLogin = true
        self.shouldShowPrompt = false
    }

    public func toggle() {
        setLaunchAtLogin(!isEnabled)
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            preferences.hasPromptedLaunchAtLogin = true
        } catch {
            // Status is refreshed immediately below to reflect true system state.
        }
        refreshStatus()
    }
}
