import XCTest
@testable import TaskCleanerCore

final class SubprocessRunnerTests: XCTestCase {
    func testRunCapturesStdoutAndStderrIndependently() {
        let runner = SubprocessRunner()
        let result = runner.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo out_line; echo err_line >&2"],
            timeout: 5.0
        )

        switch result {
        case .success(let output):
            XCTAssertTrue(output.succeeded)
            XCTAssertEqual(output.stdoutString?.trimmingCharacters(in: .whitespacesAndNewlines), "out_line")
            XCTAssertEqual(output.stderrString?.trimmingCharacters(in: .whitespacesAndNewlines), "err_line")
        case .failure(let error):
            XCTFail("Expected success, got \(error)")
        }
    }

    func testLargeStdoutDrainsWithoutPipeBufferDeadlock() {
        // 256 KiB exceeds the 16-64 KiB macOS pipe buffer; calling waitUntilExit before draining would deadlock.
        let runner = SubprocessRunner()
        let result = runner.run(
            executablePath: "/bin/sh",
            arguments: ["-c", "dd if=/dev/zero bs=1024 count=256 2>/dev/null | tr '\\0' 'A'"],
            timeout: 5.0
        )

        switch result {
        case .success(let output):
            XCTAssertTrue(output.succeeded)
            XCTAssertEqual(output.stdout.count, 256 * 1024)
        case .failure(let error):
            XCTFail("Large stdout subprocess failed or deadlocked: \(error)")
        }
    }

    func testTimeoutTerminatesHungSubprocess() {
        let runner = SubprocessRunner()
        let start = Date()
        let result = runner.run(
            executablePath: "/bin/sleep",
            arguments: ["10"],
            timeout: 0.25
        )
        let elapsed = Date().timeIntervalSince(start)

        if case .failure(.timedOut) = result {
            XCTAssertLessThan(elapsed, 3.0)
        } else {
            XCTFail("Expected timeout failure, got \(result)")
        }
    }

    func testLaunchFailureForMissingExecutable() {
        let runner = SubprocessRunner()
        let result = runner.run(
            executablePath: "/nonexistent/taskcleaner_missing_bin",
            arguments: [],
            timeout: 2.0
        )

        if case .failure(.launchFailed) = result {
            // Expected
        } else {
            XCTFail("Expected launchFailed, got \(result)")
        }
    }

    func testPosixLocaleEnvironmentAndSafePidValidation() {
        let env = SubprocessRunner.posixLocaleEnvironment(base: ["LC_ALL": "de_DE.UTF-8"])
        XCTAssertEqual(env["LC_ALL"], "C")
        XCTAssertEqual(env["LC_NUMERIC"], "C")

        XCTAssertFalse(SubprocessRunner.isSafeTargetPid(-1, currentPid: 500))
        XCTAssertFalse(SubprocessRunner.isSafeTargetPid(0, currentPid: 500))
        XCTAssertFalse(SubprocessRunner.isSafeTargetPid(1, currentPid: 500))
        XCTAssertFalse(SubprocessRunner.isSafeTargetPid(500, currentPid: 500))
        XCTAssertTrue(SubprocessRunner.isSafeTargetPid(501, currentPid: 500))
    }
}
