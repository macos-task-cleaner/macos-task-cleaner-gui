import Foundation
import AppKit
import ApplicationServices
import TaskCleanerCore

/// RAII notification observer wrapper ensuring deterministic observer removal on deallocation.
private final class NotificationSubscription: @unchecked Sendable {
    private let center: NotificationCenter
    private let token: NSObjectProtocol

    init(
        center: NotificationCenter,
        name: NSNotification.Name,
        queue: OperationQueue? = .main,
        handler: @escaping @Sendable (Notification) -> Void
    ) {
        self.center = center
        self.token = center.addObserver(forName: name, object: nil, queue: queue, using: handler)
    }

    deinit {
        center.removeObserver(token)
    }
}

/// Manages macOS Accessibility (TCC) permission sensing using `DistributedNotificationCenter`
/// and RunLoop-independent Swift Concurrency tasks (never starved during AppKit menu tracking).
@MainActor
public final class AccessibilityManager: ObservableObject {
    public static let shared = AccessibilityManager()

    @Published public private(set) var isTrusted: Bool = false
    @Published public private(set) var isPromptDismissed: Bool = false

    /// Decoupled callback invoked when TCC trust transitions from `false` to `true`.
    public var onTrustGranted: (() -> Void)?

    private let preferences: TaskCleanerPreferences
    private var subscriptions: [NotificationSubscription] = []
    private var ambientTask: Task<Void, Never>?
    private var burstTask: Task<Void, Never>?

    public init(preferences: TaskCleanerPreferences = TaskCleanerPreferences()) {
        self.preferences = preferences
        self.isPromptDismissed = preferences.isAccessibilityPromptDismissed
        self.isTrusted = Self.queryIsTrusted(prompt: false)

        setupNotificationObservers()
        if !self.isTrusted {
            startAmbientPolling()
        }
    }

    deinit {
        ambientTask?.cancel()
        burstTask?.cancel()
    }

    private func setupNotificationObservers() {
        // 1. Instant system-wide broadcast when user toggles Accessibility in System Settings
        let distributedSub = NotificationSubscription(
            center: DistributedNotificationCenter.default(),
            name: NSNotification.Name("com.apple.accessibility.api")
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatus()
            }
        }

        // 2. MenuBarExtraWindow becomes key
        let keyWindowSub = NotificationSubscription(
            center: NotificationCenter.default,
            name: NSWindow.didBecomeKeyNotification
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.refreshStatus()
                if !self.isTrusted {
                    self.startBurstPolling(duration: 4.0, interval: 0.3)
                }
            }
        }

        // 3. Application becomes active
        let activeSub = NotificationSubscription(
            center: NotificationCenter.default,
            name: NSApplication.didBecomeActiveNotification
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.refreshStatus()
                if !self.isTrusted {
                    self.startBurstPolling(duration: 4.0, interval: 0.3)
                }
            }
        }

        subscriptions = [distributedSub, keyWindowSub, activeSub]
    }

    /// Queries the live TCC Accessibility trust state directly via ApplicationServices.
    public static func queryIsTrusted(prompt: Bool = false) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Computes whether the compact inline accessibility banner should be displayed.
    public func shouldShowPrompt(isShortcutEnabled: Bool) -> Bool {
        !isTrusted && !isPromptDismissed && isShortcutEnabled
    }

    /// Backward-compatible computed convenience property.
    public var shouldShowPrompt: Bool {
        shouldShowPrompt(isShortcutEnabled: GlobalShortcutManager.shared.isEnabled)
    }

    /// Re-evaluates TCC trust state, stopping background polling immediately once granted.
    @discardableResult
    public func checkTrust(prompt: Bool = false) -> Bool {
        let trusted = Self.queryIsTrusted(prompt: prompt)

        if self.isTrusted != trusted {
            self.isTrusted = trusted
            if trusted {
                self.isPromptDismissed = false
                preferences.isAccessibilityPromptDismissed = false
                stopAmbientPolling()
                stopBurstPolling()
                onTrustGranted?()
            } else {
                startAmbientPolling()
            }
        }
        return trusted
    }

    public func refreshStatus() {
        _ = checkTrust(prompt: false)
    }

    /// Starts 1-second ambient polling using libdispatch-backed `Task.sleep`
    /// so AppKit menu tracking (`NSEventTrackingRunLoopMode`) never starves detection.
    public func startAmbientPolling() {
        guard ambientTask == nil, !isTrusted else { return }
        ambientTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self = self else { return }
                if self.checkTrust(prompt: false) {
                    return
                }
            }
        }
    }

    public func stopAmbientPolling() {
        ambientTask?.cancel()
        ambientTask = nil
    }

    /// Starts high-frequency burst polling (e.g. after launching System Settings).
    public func startBurstPolling(duration: TimeInterval = 15.0, interval: TimeInterval = 0.3) {
        stopBurstPolling()
        guard !isTrusted else { return }

        let safeInterval = max(0.1, interval)
        let maxIterations = max(1, Int(duration / safeInterval))
        let sleepNanos = UInt64(safeInterval * 1_000_000_000)

        burstTask = Task { @MainActor [weak self] in
            defer { self?.burstTask = nil }
            for _ in 0..<maxIterations {
                try? await Task.sleep(nanoseconds: sleepNanos)
                guard !Task.isCancelled, let self = self else { return }
                if self.checkTrust(prompt: false) {
                    return
                }
            }
        }
    }

    public func stopBurstPolling() {
        burstTask?.cancel()
        burstTask = nil
    }

    public func requestAuthorization() {
        _ = checkTrust(prompt: true)
        openAccessibilitySettings()
        startBurstPolling(duration: 30.0, interval: 0.3)
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func dismissPrompt() {
        self.isPromptDismissed = true
        preferences.isAccessibilityPromptDismissed = true
    }

    public func resetDismissal() {
        self.isPromptDismissed = false
        preferences.isAccessibilityPromptDismissed = false
        refreshStatus()
        if !isTrusted {
            startBurstPolling(duration: 5.0, interval: 0.3)
        }
    }
}
