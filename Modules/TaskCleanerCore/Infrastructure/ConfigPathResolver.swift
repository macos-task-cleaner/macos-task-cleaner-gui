import Foundation

/// Canonical and legacy configuration file and directory paths matching `macos-task-cleaner-core`.
public struct ConfigLocations: Equatable, Sendable {
    public let primaryDirectory: URL
    public let legacyDirectory: URL
    public let primaryFile: URL
    public let legacyFile: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.primaryDirectory = homeDirectory.appendingPathComponent(".config/mtc", isDirectory: true)
        self.legacyDirectory = homeDirectory.appendingPathComponent(".config/taskcleaner", isDirectory: true)
        self.primaryFile = primaryDirectory.appendingPathComponent("config.toml", isDirectory: false)
        self.legacyFile = legacyDirectory.appendingPathComponent("config.toml", isDirectory: false)
    }
}

/// Consistent configuration path resolution shared across file and directory actions.
/// Always prioritizes `~/.config/mtc` over legacy `~/.config/taskcleaner`.
public enum ConfigPathResolver {
    /// Resolves the existing config file URL, or `nil` if neither canonical nor legacy exists.
    public static func existingConfigFile(
        locations: ConfigLocations = ConfigLocations(),
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL? {
        if fileExists(locations.primaryFile.path) {
            return locations.primaryFile
        }
        if fileExists(locations.legacyFile.path) {
            return locations.legacyFile
        }
        return nil
    }

    /// Resolves the preferred config directory to open, prioritizing canonical `~/.config/mtc`
    /// and falling back to legacy `~/.config/taskcleaner` only when canonical does not exist.
    public static func preferredConfigDirectory(
        locations: ConfigLocations = ConfigLocations(),
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL {
        if fileExists(locations.primaryDirectory.path) {
            return locations.primaryDirectory
        }
        if fileExists(locations.legacyDirectory.path) {
            return locations.legacyDirectory
        }
        return locations.primaryDirectory
    }
}
