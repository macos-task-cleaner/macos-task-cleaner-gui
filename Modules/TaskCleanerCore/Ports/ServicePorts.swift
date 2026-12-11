import Foundation

/// Supported filesystem target locations for installing `mtc` CLI symlinks.
public enum CliInstallLocation: String, CaseIterable, Identifiable, Sendable {
    case userLocalBin = "user_local_bin"
    case systemUsrLocalBin = "system_usr_local_bin"

    public var id: String { rawValue }

    public var directoryURL: URL {
        switch self {
        case .userLocalBin:
            return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin")
        case .systemUsrLocalBin:
            return URL(fileURLWithPath: "/usr/local/bin")
        }
    }

    public var mtcSymlinkURL: URL {
        directoryURL.appendingPathComponent("mtc")
    }

    public var taskcleanerSymlinkURL: URL {
        directoryURL.appendingPathComponent("taskcleaner")
    }
}

/// Health and installation state of the companion `mtc` CLI symlinks.
public enum CliStatus: Equatable, Sendable {
    case notInstalled
    case installed(location: CliInstallLocation, destinationPath: String, isInPath: Bool)
    case broken(location: CliInstallLocation, errorDescription: String)

    public var isInstalled: Bool {
        if case .installed = self { return true }
        return false
    }
}

/// Supported macOS terminal emulators for interactive CLI testing.
public enum TerminalEmulator: String, CaseIterable, Identifiable, Sendable {
    case ghostty = "Ghostty"
    case iterm2 = "iTerm2"
    case warp = "Warp"
    case alacritty = "Alacritty"
    case kitty = "kitty"
    case appleTerminal = "Terminal"

    public var id: String { rawValue }

    public var bundleIdentifier: String {
        switch self {
        case .ghostty: return "com.mitchellh.ghostty"
        case .iterm2: return "com.googlecode.iterm2"
        case .warp: return "dev.warp.Warp-Stable"
        case .alacritty: return "org.alacritty"
        case .kitty: return "net.kovidgoyal.kitty"
        case .appleTerminal: return "com.apple.Terminal"
        }
    }

    public var displayName: String {
        switch self {
        case .ghostty: return "Ghostty"
        case .iterm2: return "iTerm2"
        case .warp: return "Warp"
        case .alacritty: return "Alacritty"
        case .kitty: return "Kitty"
        case .appleTerminal: return "Terminal"
        }
    }
}

/// Structured error returned by the `mtc` engine bridge.
public enum EngineError: Error, Equatable, Sendable {
    case binaryNotFound
    case executionFailed(exitCode: Int32)
    case decodeFailed
    case timedOut
}

// MARK: - Acyclic Service Ports

/// Port for communicating with the underlying `mtc` Rust engine.
public protocol MTCBridgeServing: Sendable {
    func findMTCBinary() -> String?
    func invalidateBinaryCache()
    func fetchSummaryResult() -> Result<DryRunSummary, EngineError>
    func executeClean(force: Bool, purge: Bool) -> Bool
    func addToWhitelist(identifier: String) -> Bool
    func removeFromWhitelist(identifier: String) -> Bool
    func terminateProcess(pid: Int, force: Bool) -> Bool
    func ensureConfigFileURL() -> URL
}

/// Port for sampling aggregated process telemetry across foreground apps and subprocess trees.
public protocol TelemetrySampling: Sendable {
    func sampleBatch(apps: [ForegroundAppDescriptor]) -> [Int32: AppTelemetry]
    func sampleSystemMemory() -> SystemMemorySnapshot
    func pruneExitedProcesses(activePids: Set<Int32>)
}

/// Port for managing companion `mtc` CLI installation and terminal execution.
public protocol CliIntegrationServing: Sendable {
    var installedTerminals: [TerminalEmulator] { get }
    var preferredTerminal: TerminalEmulator { get }
    func setPreferredTerminal(_ emulator: TerminalEmulator)
    func isLocationWritable(_ location: CliInstallLocation) -> Bool
    func detectCliStatus() -> CliStatus
    @discardableResult
    func installSymlink(to location: CliInstallLocation) throws -> (symlinkPath: String, isInPath: Bool)
    func uninstallSymlinks() throws
    func appendPathToZshrcIfNeeded(location: CliInstallLocation) -> Bool
    func testInTerminal(command: String, emulator: TerminalEmulator?)
    func revealInFinder(location: CliInstallLocation)
}
