import Foundation
import AppKit
import Darwin
import TaskCleanerCore

/// Communication bridge to the embedded or PATH-installed `mtc` Rust engine.
/// Uses deadlock-free `SubprocessRunner` for all process invocations and exposes typed results.
public final class MTCBridge: MTCBridgeServing, @unchecked Sendable {
    public static let shared = MTCBridge()

    private let runner: SubprocessRunning
    private let configLocations: ConfigLocations
    private var cachedBinaryPath: String?
    private let lock = NSLock()

    public init(
        runner: SubprocessRunning = SubprocessRunner.shared,
        configLocations: ConfigLocations = ConfigLocations()
    ) {
        self.runner = runner
        self.configLocations = configLocations
    }

    public func invalidateBinaryCache() {
        lock.lock()
        cachedBinaryPath = nil
        lock.unlock()
    }

    public func findMTCBinary() -> String? {
        lock.lock()
        if let cached = cachedBinaryPath, FileManager.default.isExecutableFile(atPath: cached) {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let bundleInternal = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/mtc").path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let possiblePaths = [
            bundleInternal,
            "\(home)/.local/bin/mtc",
            "\(home)/.local/bin/taskcleaner",
            "/usr/local/bin/mtc",
            "/opt/homebrew/bin/mtc",
            "/usr/local/bin/taskcleaner"
        ]

        for path in possiblePaths {
            if FileManager.default.isExecutableFile(atPath: path) {
                cacheBinaryPath(path)
                return path
            }
        }

        if case .success(let res) = runner.run(executablePath: "/usr/bin/which", arguments: ["mtc"], timeout: 3.0),
           res.succeeded,
           let output = res.stdoutString?.trimmingCharacters(in: .whitespacesAndNewlines),
           !output.isEmpty,
           FileManager.default.isExecutableFile(atPath: output) {
            cacheBinaryPath(output)
            return output
        }

        return nil
    }

    public func fetchSummaryResult() -> Result<DryRunSummary, EngineError> {
        guard let mtc = findMTCBinary() else {
            return .failure(.binaryNotFound)
        }

        switch runner.run(executablePath: mtc, arguments: ["--json", "--dry-run"], timeout: 10.0) {
        case .failure(.timedOut):
            return .failure(.timedOut)
        case .failure(.launchFailed):
            invalidateBinaryCache()
            return .failure(.binaryNotFound)
        case .success(let res):
            guard res.succeeded else {
                return .failure(.executionFailed(exitCode: res.exitCode))
            }
            do {
                let summary = try JSONDecoder().decode(DryRunSummary.self, from: res.stdout)
                return .success(summary)
            } catch {
                return .failure(.decodeFailed)
            }
        }
    }

    public func fetchSummary() -> DryRunSummary? {
        try? fetchSummaryResult().get()
    }

    public func executeClean(force: Bool = false, purge: Bool = false) -> Bool {
        guard let mtc = findMTCBinary() else {
            return false
        }

        var args = ["--execute"]
        if force { args.append("--force") }
        if purge { args.append("--purge") }

        let timeout: TimeInterval = purge ? 45.0 : 30.0
        guard case .success(let res) = runner.run(executablePath: mtc, arguments: args, timeout: timeout) else {
            return false
        }
        return res.succeeded
    }

    public func addToWhitelist(identifier: String) -> Bool {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let mtc = findMTCBinary() else {
            return false
        }

        guard case .success(let res) = runner.run(executablePath: mtc, arguments: ["-a", trimmed], timeout: 10.0) else {
            return false
        }
        return res.succeeded
    }

    public func removeFromWhitelist(identifier: String) -> Bool {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let mtc = findMTCBinary() else {
            return false
        }

        guard case .success(let res) = runner.run(executablePath: mtc, arguments: ["-r", trimmed], timeout: 10.0) else {
            return false
        }
        return res.succeeded
    }

    public func terminateProcess(pid: Int, force: Bool = false) -> Bool {
        guard SubprocessRunner.isSafeTargetPid(pid) else {
            return false
        }

        guard let mtc = findMTCBinary() else {
            return terminateFallback(pid: pid, force: force)
        }

        var args = ["-t", String(pid)]
        if force { args.append("--force") }

        guard case .success(let res) = runner.run(executablePath: mtc, arguments: args, timeout: 15.0) else {
            return false
        }
        return res.succeeded
    }

    /// Resolves the active config file URL, initializing `~/.config/mtc/config.toml` off-main if needed.
    public func ensureConfigFileURL() -> URL {
        if let existing = ConfigPathResolver.existingConfigFile(locations: configLocations) {
            return existing
        }

        if let mtc = findMTCBinary() {
            _ = runner.run(executablePath: mtc, arguments: ["--init-config"], timeout: 5.0)
        }
        return configLocations.primaryFile
    }

    /// Opens the TOML configuration file asynchronously so UI threads never block on `--init-config`.
    public func openConfigFile() {
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }
            let targetURL = self.ensureConfigFileURL()
            await MainActor.run {
                _ = NSWorkspace.shared.open(targetURL)
            }
        }
    }

    // MARK: - Private Helpers

    private func cacheBinaryPath(_ path: String) {
        lock.lock()
        cachedBinaryPath = path
        lock.unlock()
    }

    private func terminateFallback(pid: Int, force: Bool) -> Bool {
        guard SubprocessRunner.isSafeTargetPid(pid) else { return false }
        let targetPid = pid_t(pid)

        if let app = NSRunningApplication(processIdentifier: targetPid) {
            if force {
                _ = app.forceTerminate()
                return true
            }
            _ = app.terminate()
            let deadline = Date().addingTimeInterval(0.4)
            while !app.isTerminated && Date() < deadline {
                usleep(40_000)
            }
            if !app.isTerminated {
                _ = app.forceTerminate()
            }
            return true
        }
        return kill(targetPid, force ? SIGKILL : SIGTERM) == 0
    }
}
