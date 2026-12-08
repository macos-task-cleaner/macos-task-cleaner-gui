import Foundation

/// Escaping and shell-profile inspection utilities hardening AppleScript and CLI integration.
public enum ShellAndScriptEscaping {
    /// Escapes a string for safe embedding inside an AppleScript double-quoted literal (`"..."`).
    /// Defends against quote breakouts, backslash escapes, and control character injection.
    public static func escapeAppleScriptString(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count + 8)
        for scalar in input.unicodeScalars {
            switch scalar {
            case "\\":
                result.append("\\\\")
            case "\"":
                result.append("\\\"")
            case "\n":
                result.append("\\n")
            case "\r":
                result.append("\\r")
            case "\t":
                result.append("\\t")
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// Wraps a string in POSIX single quotes (`'...'`) with internal single quotes safely escaped as `'\''`.
    public static func escapePosixSingleQuoted(_ input: String) -> String {
        let escaped = input.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }

    /// Inspects shell profile contents (`~/.zshrc`, `~/.zprofile`, `~/.bash_profile`, etc.)
    /// to determine whether `directoryPath` is actively exported (ignoring `#` comment lines).
    /// Matches exact target directory rather than conflating `~/.local/bin` with `/usr/local/bin`.
    public static func shellRcContainsPath(
        _ content: String,
        directoryPath: String,
        homePath: String
    ) -> Bool {
        let normalizedDir = stripTrailingSlash(directoryPath)
        let normalizedHome = stripTrailingSlash(homePath)

        var candidates: [String] = [normalizedDir]
        if !normalizedHome.isEmpty && normalizedDir.hasPrefix(normalizedHome + "/") {
            let relativeSuffix = String(normalizedDir.dropFirst(normalizedHome.count))
            candidates.append("$HOME\(relativeSuffix)")
            candidates.append("${HOME}\(relativeSuffix)")
            candidates.append("~\(relativeSuffix)")
        }

        var found = false
        content.enumerateLines { rawLine, stop in
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return }

            // Strip inline comments outside quotes conservatively by splitting at " #" if present
            let effectiveLine = stripTrailingComment(trimmed)
            guard effectiveLine.contains("PATH") || effectiveLine.contains("path") else { return }

            for candidate in candidates {
                if containsExactPathToken(effectiveLine, candidate: candidate) {
                    found = true
                    stop = true
                    return
                }
            }
        }
        return found
    }

    /// Formats a clean PATH export block to append to `~/.zshrc`.
    public static func formatPathExportBlock(
        directoryPath: String,
        homePath: String,
        existingContent: String?
    ) -> String {
        let normalizedDir = stripTrailingSlash(directoryPath)
        let normalizedHome = stripTrailingSlash(homePath)

        let portablePath: String
        if !normalizedHome.isEmpty && normalizedDir.hasPrefix(normalizedHome + "/") {
            let suffix = String(normalizedDir.dropFirst(normalizedHome.count))
            portablePath = "$HOME\(suffix)"
        } else {
            portablePath = normalizedDir
        }

        let needsLeadingNewline: Bool
        if let existing = existingContent, !existing.isEmpty {
            needsLeadingNewline = !existing.hasSuffix("\n")
        } else {
            needsLeadingNewline = false
        }

        let prefix = needsLeadingNewline ? "\n\n" : (existingContent?.isEmpty == false ? "\n" : "")
        return "\(prefix)# Task Cleaner CLI\nexport PATH=\"\(portablePath):$PATH\"\n"
    }

    private static func stripTrailingSlash(_ path: String) -> String {
        var result = path
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    private static func stripTrailingComment(_ line: String) -> String {
        var inSingle = false
        var inDouble = false
        var previousWasWhitespace = true

        for index in line.indices {
            let ch = line[index]
            if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if ch == "#" && !inSingle && !inDouble && previousWasWhitespace {
                return String(line[..<index])
            }
            previousWasWhitespace = ch.isWhitespace
        }
        return line
    }

    /// Checks that `candidate` appears bounded by shell path delimiters (`:`, `"`, `'`, `=`, whitespace, `(`, `)`).
    private static func containsExactPathToken(_ line: String, candidate: String) -> Bool {
        var searchStart = line.startIndex
        while let range = line.range(of: candidate, range: searchStart..<line.endIndex) {
            let validLeading: Bool
            if range.lowerBound == line.startIndex {
                validLeading = true
            } else {
                let prev = line[line.index(before: range.lowerBound)]
                validLeading = isPathDelimiter(prev)
            }

            let validTrailing: Bool
            if range.upperBound == line.endIndex {
                validTrailing = true
            } else {
                let next = line[range.upperBound]
                validTrailing = isPathDelimiter(next) || next == "/"
            }

            if validLeading && validTrailing {
                return true
            }
            searchStart = range.upperBound
        }
        return false
    }

    private static func isPathDelimiter(_ ch: Character) -> Bool {
        ch.isWhitespace || ch == ":" || ch == "\"" || ch == "'" || ch == "=" || ch == "(" || ch == ")" || ch == ";"
    }
}
