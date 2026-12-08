import XCTest
@testable import TaskCleanerCore

final class ShellAndScriptEscapingTests: XCTestCase {
    func testEscapeAppleScriptNeutralizesQuotesBackslashesAndNewlines() {
        let malicious = "mtc --help\"; do shell script \"whoami\" \\\n#comment"
        let escaped = ShellAndScriptEscaping.escapeAppleScriptString(malicious)

        XCTAssertEqual(escaped, "mtc --help\\\"; do shell script \\\"whoami\\\" \\\\\\n#comment")
        XCTAssertFalse(escaped.contains("\n"))
    }

    func testEscapePosixSingleQuotedNeutralizesQuotes() {
        XCTAssertEqual(
            ShellAndScriptEscaping.escapePosixSingleQuoted("mtc --help"),
            "'mtc --help'"
        )
        XCTAssertEqual(
            ShellAndScriptEscaping.escapePosixSingleQuoted("echo 'hi' && $(id)"),
            "'echo '\\''hi'\\'' && $(id)'"
        )
    }

    func testShellRcContainsPathDistinguishesDirectoriesAndIgnoresComments() {
        let home = "/Users/alice"
        let rcWithLocalBin = """
        # export PATH="/usr/local/bin:$PATH"
        export PATH="$HOME/.local/bin:$PATH"
        """

        XCTAssertTrue(
            ShellAndScriptEscaping.shellRcContainsPath(rcWithLocalBin, directoryPath: "/Users/alice/.local/bin", homePath: home)
        )
        // Must NOT confuse ~/.local/bin with /usr/local/bin or match commented lines!
        XCTAssertFalse(
            ShellAndScriptEscaping.shellRcContainsPath(rcWithLocalBin, directoryPath: "/usr/local/bin", homePath: home)
        )

        let rcWithTilde = "export PATH=\"~/.local/bin:$PATH\""
        XCTAssertTrue(
            ShellAndScriptEscaping.shellRcContainsPath(rcWithTilde, directoryPath: "/Users/alice/.local/bin", homePath: home)
        )

        let rcWithInlineComment = "export PATH=\"/opt/other/bin:$PATH\" # /Users/alice/.local/bin"
        XCTAssertFalse(
            ShellAndScriptEscaping.shellRcContainsPath(rcWithInlineComment, directoryPath: "/Users/alice/.local/bin", homePath: home)
        )
    }

    func testFormatPathExportBlockUsesPortableHomePath() {
        let block = ShellAndScriptEscaping.formatPathExportBlock(
            directoryPath: "/Users/alice/.local/bin",
            homePath: "/Users/alice",
            existingContent: "export EDITOR=vim"
        )
        XCTAssertTrue(block.hasPrefix("\n\n# Task Cleaner CLI\n"))
        XCTAssertTrue(block.contains("export PATH=\"$HOME/.local/bin:$PATH\""))
    }
}
