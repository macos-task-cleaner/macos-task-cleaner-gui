import Foundation
import AppKit
import UniformTypeIdentifiers
import TaskCleanerCore

/// Manages companion `mtc` CLI symlink installation, PATH diagnostics, and safe terminal testing.
public final class CliIntegrationManager: CliIntegrationServing, @unchecked Sendable {
    public static let shared = CliIntegrationManager()

    private let preferences: TaskCleanerPreferences
    private let bridge: MTCBridgeServing

    public init(
        preferences: TaskCleanerPreferences = TaskCleanerPreferences(),
        bridge: MTCBridgeServing = MTCBridge.shared
    ) {
        self.preferences = preferences
        self.bridge = bridge
    }

    public var installedTerminals: [TerminalEmulator] {
        let all = TerminalEmulator.allCases.filter { $0.isInstalled }
        return all.isEmpty ? [.appleTerminal] : all
    }

    public var preferredTerminal: TerminalEmulator {
        get {
            // 1. User's explicit preference
            if let saved = preferences.preferredTerminalRawValue,
               let emulator = TerminalEmulator(rawValue: saved),
               emulator.isInstalled {
                return emulator
            }

            // 2. LaunchServices default handler for `.command` shell scripts (no dummy `/tmp` file)
            if let commandType = UTType(filenameExtension: "command"),
               let handlerUrl = NSWorkspace.shared.urlForApplication(toOpen: commandType),
               let bundle = Bundle(url: handlerUrl),
               let bundleId = bundle.bundleIdentifier {
                for emulator in TerminalEmulator.allCases where emulator.bundleIdentifier == bundleId && emulator.isInstalled {
                    return emulator
                }
            }

            // 3. Running third-party terminal emulator
            for emulator in installedTerminals where emulator.isRunning && emulator != .appleTerminal {
                return emulator
            }

            // 4. Priority fallback
            let priorityOrder: [TerminalEmulator] = [.ghostty, .iterm2, .warp, .alacritty, .kitty, .appleTerminal]
            for emulator in priorityOrder where emulator.isInstalled {
                return emulator
            }

            return .appleTerminal
        }
        set {
            preferences.preferredTerminalRawValue = newValue.rawValue
        }
    }

    public func setPreferredTerminal(_ emulator: TerminalEmulator) {
        self.preferredTerminal = emulator
    }

    /// Checks whether `location.directoryURL` is actively exported in process `PATH` or user shell profiles.
    public func isLocationInPath(_ location: CliInstallLocation) -> Bool {
        let dirPath = location.directoryURL.path
        let envPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let pathEntries = envPath.split(separator: ":").map { entry -> String in
            var s = String(entry)
            while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
            return s
        }
        if pathEntries.contains(dirPath) {
            return true
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let shellProfiles = [
            "\(home)/.zshrc",
            "\(home)/.zprofile",
            "\(home)/.bash_profile",
            "\(home)/.bashrc",
            "\(home)/.profile"
        ]
        for profilePath in shellProfiles {
            if let content = try? String(contentsOfFile: profilePath, encoding: .utf8),
               ShellAndScriptEscaping.shellRcContainsPath(content, directoryPath: dirPath, homePath: home) {
                return true
            }
        }
        return false
    }

    public func isLocationWritable(_ location: CliInstallLocation) -> Bool {
        let fileManager = FileManager.default
        let path = location.directoryURL.path
        if fileManager.fileExists(atPath: path) {
            return fileManager.isWritableFile(atPath: path)
        }
        let parent = location.directoryURL.deletingLastPathComponent().path
        return fileManager.isWritableFile(atPath: parent)
    }

    /// Locates the bundled or locally compiled `mtc` binary entity (excluding symlinks we manage).
    public func locateEmbeddedMtcBinary() -> String? {
        let fileManager = FileManager.default

        // 1. Embedded binary inside currently running `.app` bundle
        let bundleInternal = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/mtc").path
        if fileManager.isExecutableFile(atPath: bundleInternal) {
            return bundleInternal
        }

        // 2. Standard `/Applications/TaskCleaner.app` install bundle
        let standardApp = "/Applications/TaskCleaner.app/Contents/MacOS/mtc"
        if fileManager.isExecutableFile(atPath: standardApp) {
            return standardApp
        }

        // 3. Sibling workspace relative CLI build (for local development environments)
        let workspaceParent = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .path
        let localCliBuilds = [
            "\(workspaceParent)/macos-task-cleaner-cli/target/release/mtc",
            "\(workspaceParent)/macos-task-cleaner-cli/dist/universal/mtc",
            "\(workspaceParent)/macos-task-cleaner-cli/dist/arm64/mtc"
        ]
        for candidate in localCliBuilds where fileManager.isExecutableFile(atPath: candidate) {
            return candidate
        }

        // 4. Bridge discovery (excluding managed symlink paths to prevent symlink loops)
        if let found = bridge.findMTCBinary() {
            let resolved = URL(fileURLWithPath: found).resolvingSymlinksInPath().path
            let managedPaths = Set(CliInstallLocation.allCases.flatMap {
                [$0.mtcSymlinkURL.path, $0.taskcleanerSymlinkURL.path]
            })
            if !managedPaths.contains(found) && !managedPaths.contains(resolved) {
                return resolved
            }
        }

        return nil
    }

    public func detectCliStatus() -> CliStatus {
        let fileManager = FileManager.default

        for location in CliInstallLocation.allCases {
            let mtcSymlink = location.mtcSymlinkURL.path
            var isDir: ObjCBool = false
            let exists = fileManager.fileExists(atPath: mtcSymlink, isDirectory: &isDir)
            let isSymlink = (try? fileManager.destinationOfSymbolicLink(atPath: mtcSymlink)) != nil

            if exists || isSymlink {
                do {
                    let dest = try fileManager.destinationOfSymbolicLink(atPath: mtcSymlink)
                    let resolvedUrl = URL(fileURLWithPath: dest, relativeTo: location.directoryURL).standardized
                    if fileManager.isExecutableFile(atPath: resolvedUrl.path) {
                        let inPath = isLocationInPath(location)
                        return .installed(location: location, destinationPath: resolvedUrl.path, isInPath: inPath)
                    } else {
                        return .broken(location: location, errorDescription: "Target binary missing or not executable: \(resolvedUrl.path)")
                    }
                } catch {
                    if fileManager.isExecutableFile(atPath: mtcSymlink) {
                        let inPath = isLocationInPath(location)
                        return .installed(location: location, destinationPath: mtcSymlink, isInPath: inPath)
                    }
                    return .broken(location: location, errorDescription: error.localizedDescription)
                }
            }
        }

        return .notInstalled
    }

    @discardableResult
    public func installSymlink(to location: CliInstallLocation) throws -> (symlinkPath: String, isInPath: Bool) {
        guard let sourceBinary = locateEmbeddedMtcBinary() else {
            throw NSError(
                domain: "TaskCleanerCLI",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "Bundled mtc engine executable not found. Please verify app installation."]
            )
        }

        let fileManager = FileManager.default
        let dirURL = location.directoryURL

        if !fileManager.fileExists(atPath: dirURL.path) {
            try fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true, attributes: nil)
        }

        let targets = [location.mtcSymlinkURL, location.taskcleanerSymlinkURL]
        for target in targets {
            let path = target.path
            if fileManager.fileExists(atPath: path) || (try? fileManager.destinationOfSymbolicLink(atPath: path)) != nil {
                try fileManager.removeItem(at: target)
            }
            try fileManager.createSymbolicLink(at: target, withDestinationURL: URL(fileURLWithPath: sourceBinary))
        }

        bridge.invalidateBinaryCache()
        let inPath = isLocationInPath(location)
        return (location.mtcSymlinkURL.path, inPath)
    }

    public func uninstallSymlinks() throws {
        let fileManager = FileManager.default
        for location in CliInstallLocation.allCases {
            let targets = [location.mtcSymlinkURL, location.taskcleanerSymlinkURL]
            for target in targets {
                if fileManager.fileExists(atPath: target.path) || (try? fileManager.destinationOfSymbolicLink(atPath: target.path)) != nil {
                    try fileManager.removeItem(at: target)
                }
            }
        }
        bridge.invalidateBinaryCache()
    }

    public func appendPathToZshrcIfNeeded(location: CliInstallLocation) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let zshrcURL = URL(fileURLWithPath: "\(home)/.zshrc")
        let dirPath = location.directoryURL.path

        if FileManager.default.fileExists(atPath: zshrcURL.path) {
            let existingContent = try? String(contentsOf: zshrcURL, encoding: .utf8)
            if let existing = existingContent,
               ShellAndScriptEscaping.shellRcContainsPath(existing, directoryPath: dirPath, homePath: home) {
                return true
            }
            let block = ShellAndScriptEscaping.formatPathExportBlock(
                directoryPath: dirPath,
                homePath: home,
                existingContent: existingContent
            )
            guard let data = block.data(using: .utf8) else { return false }
            do {
                let handle = try FileHandle(forWritingTo: zshrcURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                return true
            } catch {
                return false
            }
        } else {
            let block = ShellAndScriptEscaping.formatPathExportBlock(
                directoryPath: dirPath,
                homePath: home,
                existingContent: nil
            )
            do {
                try block.write(to: zshrcURL, atomically: true, encoding: .utf8)
                return true
            } catch {
                return false
            }
        }
    }

    public func testInTerminal(command: String = "mtc --help", emulator: TerminalEmulator? = nil) {
        let target = emulator ?? self.preferredTerminal
        let escapedAppleScript = ShellAndScriptEscaping.escapeAppleScriptString(command)

        switch target {
        case .ghostty:
            let script = """
            tell application "Ghostty"
                activate
                set cfg to (new surface configuration)
                set initial input of cfg to "\(escapedAppleScript)\\n"
                new window with configuration cfg
            end tell
            """
            var scriptError: NSDictionary?
            if let appleScript = NSAppleScript(source: script) {
                appleScript.executeAndReturnError(&scriptError)
            }
            if scriptError != nil {
                launchTerminalProcess(
                    arguments: ["-na", "Ghostty.app", "--args", "-e", "zsh", "-c", "eval \"$1\"; exec zsh", "_", command]
                )
            }

        case .iterm2:
            let script = """
            tell application "iTerm"
                activate
                set newWindow to (create window with default profile)
                tell current session of newWindow
                    write text "\(escapedAppleScript)"
                end tell
            end tell
            """
            if let appleScript = NSAppleScript(source: script) {
                var error: NSDictionary?
                appleScript.executeAndReturnError(&error)
            }

        case .appleTerminal:
            let script = """
            tell application "Terminal"
                activate
                do script "\(escapedAppleScript)"
            end tell
            """
            if let appleScript = NSAppleScript(source: script) {
                var error: NSDictionary?
                appleScript.executeAndReturnError(&error)
            }

        case .warp, .alacritty, .kitty:
            launchTerminalProcess(
                arguments: ["-a", target.rawValue, "--args", "-e", "zsh", "-c", "eval \"$1\"; exec zsh", "_", command]
            )
        }
    }

    public func revealInFinder(location: CliInstallLocation) {
        let target = location.mtcSymlinkURL
        if FileManager.default.fileExists(atPath: target.path) || (try? FileManager.default.destinationOfSymbolicLink(atPath: target.path)) != nil {
            NSWorkspace.shared.activateFileViewerSelecting([target])
        } else {
            NSWorkspace.shared.open(location.directoryURL)
        }
    }

    private func launchTerminalProcess(arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = arguments
        try? process.run()
    }
}
