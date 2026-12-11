import Foundation
import SwiftUI
import AppKit
import TaskCleanerCore

/// Main application state coordinator using dependency injection, single-flight refresh generation gating,
/// cached sorted projections, debounced workspace listeners, and decoupled mutation vs refresh states.
@MainActor
public final class TaskCleanerViewModel: ObservableObject {
    @Published public private(set) var summary: DryRunSummary?
    @Published public private(set) var memorySnapshot: SystemMemorySnapshot?
    @Published public private(set) var sortedTargets: [TargetAppEntry] = []
    @Published public private(set) var sortedProtected: [ProtectedAppEntry] = []
    @Published public private(set) var isRefreshing: Bool = false
    @Published public private(set) var isMutating: Bool = false
    @Published public private(set) var engineError: EngineError?
    @Published public var statusMessage: String?
    @Published public var selectedTab: CleanerTab = .targets
    @Published public private(set) var cliStatus: CliStatus = .notInstalled
    @Published public private(set) var preferredTerminal: TerminalEmulator = .appleTerminal
    @Published public private(set) var installedTerminals: [TerminalEmulator] = [.appleTerminal]

    @Published public var sortMode: ProcessSortMode {
        didSet {
            preferences.sortMode = sortMode
            recomputeSortedEntries()
        }
    }

    @Published public var showDetailedMetrics: Bool {
        didSet { preferences.showDetailedMetrics = showDetailedMetrics }
    }

    @Published public var showAppIdentifier: Bool {
        didSet { preferences.showAppIdentifier = showAppIdentifier }
    }

    @Published public var showSortButton: Bool {
        didSet { preferences.showSortButton = showSortButton }
    }

    /// Composite busy indicator for header spinner and row/action disabling.
    public var isWorking: Bool {
        isRefreshing || isMutating
    }

    public var isCliInstalled: Bool {
        cliStatus.isInstalled
    }

    public var isSystemCliLocationWritable: Bool {
        cliService.isLocationWritable(.systemUsrLocalBin)
    }

    // Dependencies
    private let bridge: MTCBridgeServing
    private let telemetry: TelemetrySampling
    private let cliService: CliIntegrationServing
    private let preferences: TaskCleanerPreferences
    private let configLocations: ConfigLocations

    // Concurrency & Observer State
    public private(set) var isMenuTracking: Bool = false
    private var refreshGeneration: UInt64 = 0
    private var activeRefreshTask: Task<Void, Never>?
    private var livePollingTask: Task<Void, Never>?
    private var workspaceDebounceTask: Task<Void, Never>?
    private var cliRefreshTask: Task<Void, Never>?
    private var statusDismissTask: Task<Void, Never>?
    private var lastCliRefreshDate: Date = .distantPast
    private var menuObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    public init(
        bridge: MTCBridgeServing = MTCBridge.shared,
        telemetry: TelemetrySampling = ProcessTelemetrySampler.shared,
        cliService: CliIntegrationServing = CliIntegrationManager.shared,
        preferences: TaskCleanerPreferences = TaskCleanerPreferences(),
        configLocations: ConfigLocations = ConfigLocations()
    ) {
        self.bridge = bridge
        self.telemetry = telemetry
        self.cliService = cliService
        self.preferences = preferences
        self.configLocations = configLocations

        self.sortMode = preferences.sortMode
        self.showDetailedMetrics = preferences.showDetailedMetrics
        self.showAppIdentifier = preferences.showAppIdentifier
        self.showSortButton = preferences.showSortButton
        self.memorySnapshot = telemetry.sampleSystemMemory()

        setupMenuTrackingObservers()
        refreshCliStatus(force: true)
        refresh(silent: true)
    }

    deinit {
        activeRefreshTask?.cancel()
        livePollingTask?.cancel()
        workspaceDebounceTask?.cancel()
        cliRefreshTask?.cancel()
        statusDismissTask?.cancel()
        for obs in menuObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            nc.removeObserver(obs)
        }
    }

    // MARK: - Single-Flight Generation-Gated Process Refresh

    public func refresh(silent: Bool = false) {
        guard !isMenuTracking else { return }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        activeRefreshTask?.cancel()

        if !silent {
            isRefreshing = true
        }

        let bridge = self.bridge
        let telemetry = self.telemetry
        let activeLanguage = I18n.shared.currentLanguage

        activeRefreshTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer {
                if !silent && generation == self.refreshGeneration {
                    self.isRefreshing = false
                }
            }

            let (summaryResult, latestMemory) = await Task.detached(priority: .userInitiated) {
                (bridge.fetchSummaryResult(), telemetry.sampleSystemMemory())
            }.value

            guard !Task.isCancelled, generation == self.refreshGeneration, !self.isMenuTracking else {
                return
            }

            if self.memorySnapshot != latestMemory {
                self.memorySnapshot = latestMemory
            }

            switch summaryResult {
            case .failure(let error):
                self.engineError = error
                if !silent && error == .binaryNotFound {
                    self.showTransientStatus("mtc engine not found", duration: 2.5)
                }
                return

            case .success(let rawSummary):
                self.engineError = nil
                let uniquePids = rawSummary.allUniquePids
                let bundleIds = rawSummary.allUniqueBundleIds

                // Safely capture NSRunningApplication bundle paths on MainActor before hopping off-main.
                let descriptors: [ForegroundAppDescriptor] = uniquePids.map { pid in
                    let bundlePath = NSRunningApplication(processIdentifier: pid)?.bundleURL?.path
                    return ForegroundAppDescriptor(pid: pid, bundlePath: bundlePath)
                }

                let enrichedSummary = await Task.detached(priority: .userInitiated) { () -> DryRunSummary in
                    let telemetryMap = telemetry.sampleBatch(apps: descriptors)
                    telemetry.pruneExitedProcesses(activePids: Set(uniquePids))
                    AppDisplayNameResolver.shared.prewarm(bundleIds: bundleIds, language: activeLanguage)
                    return rawSummary.enriched(with: telemetryMap)
                }.value

                guard !Task.isCancelled, generation == self.refreshGeneration, !self.isMenuTracking else {
                    return
                }

                if self.summary != enrichedSummary {
                    self.summary = enrichedSummary
                    self.recomputeSortedEntries()
                }

                self.refreshCliStatusIfStale()
                AccessibilityManager.shared.refreshStatus()
            }
        }
    }

    private func recomputeSortedEntries() {
        guard let currentSummary = summary else {
            sortedTargets = []
            sortedProtected = []
            return
        }
        sortedTargets = ProcessSorter.sort(currentSummary.targets, by: sortMode)
        sortedProtected = ProcessSorter.sort(currentSummary.protected_apps, by: sortMode)
    }

    // MARK: - Live Monitoring (Popover Lifecycle)

    public func startLiveMonitoring() {
        refresh(silent: true)
        refreshCliStatus(force: true)
        LaunchAtLoginManager.shared.refreshStatus()

        livePollingTask?.cancel()
        livePollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, let self = self else { return }
                guard !self.isMutating, !self.isMenuTracking else { continue }
                self.refresh(silent: true)
            }
        }

        startWorkspaceObservers()
    }

    public func stopLiveMonitoring() {
        livePollingTask?.cancel()
        livePollingTask = nil
        workspaceDebounceTask?.cancel()
        workspaceDebounceTask = nil
        stopWorkspaceObservers()
    }

    private func setupMenuTrackingObservers() {
        let dc = NotificationCenter.default
        let beginObs = dc.addObserver(
            forName: NSMenu.didBeginTrackingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isMenuTracking = true
            }
        }
        let endObs = dc.addObserver(
            forName: NSMenu.didEndTrackingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isMenuTracking = false
            }
        }
        menuObservers = [beginObs, endObs]
    }

    private func startWorkspaceObservers() {
        stopWorkspaceObservers()
        let nc = NSWorkspace.shared.notificationCenter
        let events: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification
        ]

        workspaceObservers = events.map { name in
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleDebouncedWorkspaceRefresh()
                }
            }
        }
    }

    private func stopWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            nc.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    /// Coalesces rapid workspace launch/activate/terminate bursts into a single refresh.
    private func scheduleDebouncedWorkspaceRefresh() {
        guard !isMenuTracking, !isMutating else { return }
        workspaceDebounceTask?.cancel()
        workspaceDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled, let self = self, !self.isMenuTracking, !self.isMutating else { return }
            self.refresh(silent: true)
        }
    }

    // MARK: - Cancellable Transient Status Feedback

    public func showTransientStatus(_ message: String, duration: TimeInterval = 2.0) {
        statusDismissTask?.cancel()
        statusMessage = message
        let nanos = UInt64(max(0.5, duration) * 1_000_000_000)
        statusDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }

    // MARK: - Core Process & Whitelist Mutations

    public func cleanAll(force: Bool = false, purge: Bool = false) {
        guard !isMutating else { return }
        activeRefreshTask?.cancel()
        statusDismissTask?.cancel()
        isMutating = true
        statusMessage = I18n.shared.t(.status_terminating_all)

        let bridge = self.bridge
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let success = await Task.detached(priority: .userInitiated) {
                bridge.executeClean(force: force, purge: purge)
            }.value

            self.isMutating = false
            self.refresh(silent: true)

            let finalMsg = success
                ? I18n.shared.t(.status_all_terminated)
                : I18n.shared.t(.status_some_unresponsive)
            self.showTransientStatus(finalMsg, duration: 2.0)
        }
    }

    public func triggerGlobalShortcutClean() {
        guard !isMutating else { return }
        cleanAll(force: false, purge: false)
    }

    public func terminateTarget(_ app: TargetAppEntry) {
        guard !isMutating else { return }
        activeRefreshTask?.cancel()
        statusDismissTask?.cancel()
        isMutating = true
        let appName = app.localizedName(in: I18n.shared)
        statusMessage = I18n.shared.format(.status_terminating_app, appName)

        let bridge = self.bridge
        let pid = app.pid
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let success = await Task.detached(priority: .userInitiated) {
                bridge.terminateProcess(pid: pid, force: false)
            }.value

            self.isMutating = false
            self.refresh(silent: true)

            let finalMsg = success
                ? I18n.shared.format(.status_app_terminated, appName)
                : I18n.shared.format(.status_app_terminate_failed, appName)
            self.showTransientStatus(finalMsg, duration: 1.5)
        }
    }

    public func whitelistApp(_ app: TargetAppEntry) {
        guard !isMutating else { return }
        activeRefreshTask?.cancel()
        statusDismissTask?.cancel()
        isMutating = true
        let appName = app.localizedName(in: I18n.shared)
        let identifier = app.effectiveIdentifier
        statusMessage = I18n.shared.format(.status_added_whitelist, appName)

        let bridge = self.bridge
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let success = await Task.detached(priority: .userInitiated) {
                bridge.addToWhitelist(identifier: identifier)
            }.value

            self.isMutating = false
            self.refresh(silent: true)

            if success {
                self.showTransientStatus(I18n.shared.format(.status_added_whitelist, appName), duration: 2.0)
            } else {
                self.showTransientStatus("Failed to protect \(appName)", duration: 2.5)
            }
        }
    }

    public func unprotectApp(_ app: ProtectedAppEntry) {
        guard !isMutating else { return }
        activeRefreshTask?.cancel()
        statusDismissTask?.cancel()
        isMutating = true
        let appName = app.localizedName(in: I18n.shared)
        let identifier = app.effectiveIdentifier
        statusMessage = I18n.shared.format(.status_removed_whitelist, appName)

        let bridge = self.bridge
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let success = await Task.detached(priority: .userInitiated) {
                bridge.removeFromWhitelist(identifier: identifier)
            }.value

            self.isMutating = false
            self.refresh(silent: true)

            if success {
                self.showTransientStatus(I18n.shared.format(.status_removed_whitelist, appName), duration: 2.0)
            } else {
                self.showTransientStatus("Failed to unprotect \(appName)", duration: 2.5)
            }
        }
    }

    // MARK: - Configuration Files

    public func openConfigFile() {
        let bridge = self.bridge
        Task.detached(priority: .userInitiated) {
            let url = bridge.ensureConfigFileURL()
            await MainActor.run {
                _ = NSWorkspace.shared.open(url)
            }
        }
    }

    public func openConfigDirectory() {
        let dir = ConfigPathResolver.preferredConfigDirectory(locations: configLocations)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        NSWorkspace.shared.open(dir)
    }

    // MARK: - Companion CLI Integration (Throttled Off-Main Detection)

    private func refreshCliStatusIfStale() {
        if Date().timeIntervalSince(lastCliRefreshDate) >= 15.0 {
            refreshCliStatus(force: false)
        }
    }

    public func refreshCliStatus(force: Bool = true) {
        if !force && Date().timeIntervalSince(lastCliRefreshDate) < 15.0 {
            return
        }
        lastCliRefreshDate = Date()
        cliRefreshTask?.cancel()

        let cli = self.cliService
        cliRefreshTask = Task { @MainActor [weak self] in
            let snapshot = await Task.detached(priority: .utility) {
                (
                    status: cli.detectCliStatus(),
                    preferred: cli.preferredTerminal,
                    installed: cli.installedTerminals
                )
            }.value

            guard !Task.isCancelled, let self = self else { return }
            if self.cliStatus != snapshot.status {
                self.cliStatus = snapshot.status
            }
            if self.preferredTerminal != snapshot.preferred {
                self.preferredTerminal = snapshot.preferred
            }
            if self.installedTerminals != snapshot.installed {
                self.installedTerminals = snapshot.installed
            }
        }
    }

    public func installCli(to location: CliInstallLocation = .userLocalBin) {
        do {
            let (symlinkPath, isInPath) = try cliService.installSymlink(to: location)
            refreshCliStatus(force: true)
            showTransientStatus(I18n.shared.t(.status_cli_installed), duration: 3.0)

            let alert = NSAlert()
            if !isInPath {
                alert.messageText = I18n.shared.t(.install_cli_path_missing_title)
                alert.informativeText = I18n.shared.format(.install_cli_path_missing_desc, symlinkPath)
                alert.alertStyle = .warning
                alert.addButton(withTitle: I18n.shared.t(.btn_add_to_zshrc))
                alert.addButton(withTitle: I18n.shared.t(.btn_ready))

                NSApp.activate(ignoringOtherApps: true)
                let response = alert.runModal()
                if response == .alertFirstButtonReturn {
                    if cliService.appendPathToZshrcIfNeeded(location: location) {
                        showTransientStatus(I18n.shared.t(.status_zshrc_updated), duration: 3.0)
                        refreshCliStatus(force: true)
                    }
                }
            } else {
                alert.messageText = I18n.shared.t(.install_cli_success_title)
                alert.informativeText = I18n.shared.format(.install_cli_success_desc, symlinkPath)
                alert.alertStyle = .informational
                alert.addButton(withTitle: I18n.shared.t(.btn_ready))

                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        } catch {
            showTransientStatus("\(I18n.shared.t(.status_cli_install_failed)): \(error.localizedDescription)", duration: 3.0)
            refreshCliStatus(force: true)
        }
    }

    public func installCliCommand() {
        installCli(to: .userLocalBin)
    }

    public func uninstallCli() {
        do {
            try cliService.uninstallSymlinks()
            refreshCliStatus(force: true)
            showTransientStatus(I18n.shared.t(.status_cli_uninstalled), duration: 3.0)
        } catch {
            showTransientStatus(error.localizedDescription, duration: 3.0)
        }
    }

    public func setPreferredTerminal(_ emulator: TerminalEmulator) {
        cliService.setPreferredTerminal(emulator)
        self.preferredTerminal = emulator
    }

    public func testCliInTerminal(emulator: TerminalEmulator? = nil) {
        cliService.testInTerminal(command: "mtc --help", emulator: emulator)
    }

    public func revealCliInFinder() {
        switch cliStatus {
        case .installed(let loc, _, _), .broken(let loc, _):
            cliService.revealInFinder(location: loc)
        case .notInstalled:
            cliService.revealInFinder(location: .userLocalBin)
        }
    }

    // MARK: - Utilities & About Dialog

    public func revealInFinder(pid: Int) {
        if let app = NSRunningApplication(processIdentifier: pid_t(pid)),
           let url = app.bundleURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    public func copyToClipboard(text: String, label: String? = nil) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        if let label = label {
            showTransientStatus(label, duration: 1.5)
        }
    }

    public func showAboutDialog() {
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"

        let alert = NSAlert()
        alert.messageText = "Task Cleaner \(appVersion)"
        alert.informativeText = """
        Copyright (c) 2026 DonJone. All rights reserved.

        Dual-Licensed: GNU AGPLv3 / Commercial License

        Free and open source for personal and community use under GNU AGPLv3.
        Commercial bundling, proprietary closed-source integration, SaaS operation, or white-labeling requires a commercial license.
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Commercial Policy")
        alert.addButton(withTitle: "GitHub")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            if let url = URL(string: "https://github.com/macos-task-cleaner/macos-task-cleaner-gui/blob/main/COMMERCIAL.md") {
                NSWorkspace.shared.open(url)
            }
        } else if response == .alertThirdButtonReturn {
            if let url = URL(string: "https://github.com/macos-task-cleaner/macos-task-cleaner-gui") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
