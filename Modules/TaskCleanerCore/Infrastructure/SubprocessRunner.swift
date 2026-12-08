import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Captured result of a completed child subprocess invocation.
public struct SubprocessResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data

    public init(exitCode: Int32, stdout: Data, stderr: Data) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var succeeded: Bool {
        exitCode == 0
    }

    public var stdoutString: String? {
        String(data: stdout, encoding: .utf8)
    }

    public var stderrString: String? {
        String(data: stderr, encoding: .utf8)
    }
}

/// Typed subprocess execution failures.
public enum SubprocessError: Error, Equatable, Sendable {
    case launchFailed(String)
    case timedOut(TimeInterval)
}

/// Protocol port for executing external commands (enables deterministic unit tests without spawning real binaries).
public protocol SubprocessRunning: Sendable {
    func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String]?,
        timeout: TimeInterval
    ) -> Result<SubprocessResult, SubprocessError>
}

public extension SubprocessRunning {
    func run(
        executablePath: String,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        timeout: TimeInterval = 10.0
    ) -> Result<SubprocessResult, SubprocessError> {
        run(
            executablePath: executablePath,
            arguments: arguments,
            environment: environment,
            timeout: timeout
        )
    }
}

/// Thread-safe data container for concurrent pipe draining without Swift concurrency warnings.
private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    func set(_ data: Data) {
        lock.lock()
        storage = data
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        let copy = storage
        lock.unlock()
        return copy
    }
}

/// Deadlock-free subprocess runner with concurrent stdout/stderr pipe draining and bounded timeout enforcement.
///
/// Always drains stdout and stderr pipes concurrently *before* waiting for child exit,
/// preventing classic POSIX pipe-buffer deadlocks when `mtc --json` or `/bin/ps` outputs > 16 KB.
public final class SubprocessRunner: SubprocessRunning, @unchecked Sendable {
    public static let shared = SubprocessRunner()

    private let ioQueue: DispatchQueue

    public init(ioQueue: DispatchQueue = DispatchQueue(label: "com.donjone.taskcleaner.subprocess.io", qos: .userInitiated, attributes: .concurrent)) {
        self.ioQueue = ioQueue
    }

    public func run(
        executablePath: String,
        arguments: [String] = [],
        environment: [String: String]? = nil,
        timeout: TimeInterval = 10.0
    ) -> Result<SubprocessResult, SubprocessError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        if let environment = environment {
            process.environment = environment
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        let exitSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            exitSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            try? stdoutPipe.fileHandleForReading.close()
            try? stderrPipe.fileHandleForReading.close()
            return .failure(.launchFailed(error.localizedDescription))
        }

        let stdoutBox = LockedDataBox()
        let stderrBox = LockedDataBox()
        let readGroup = DispatchGroup()

        let stdoutReadHandle = stdoutPipe.fileHandleForReading
        let stderrReadHandle = stderrPipe.fileHandleForReading

        readGroup.enter()
        ioQueue.async {
            defer {
                try? stdoutReadHandle.close()
                readGroup.leave()
            }
            if let data = try? stdoutReadHandle.readToEnd() {
                stdoutBox.set(data)
            }
        }

        readGroup.enter()
        ioQueue.async {
            defer {
                try? stderrReadHandle.close()
                readGroup.leave()
            }
            if let data = try? stderrReadHandle.readToEnd() {
                stderrBox.set(data)
            }
        }

        let effectiveTimeout = max(0.1, timeout)
        let waitOutcome = exitSemaphore.wait(timeout: .now() + effectiveTimeout)
        if waitOutcome == .timedOut {
            if process.isRunning {
                process.terminate()
                if exitSemaphore.wait(timeout: .now() + 0.3) == .timedOut, process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                    _ = exitSemaphore.wait(timeout: .now() + 0.5)
                }
            }
            _ = readGroup.wait(timeout: .now() + 0.5)
            return .failure(.timedOut(effectiveTimeout))
        }

        // Wait for concurrent pipe readers to reach EOF (bounded in case a grandchild inherited FDs).
        _ = readGroup.wait(timeout: .now() + 1.0)

        return .success(
            SubprocessResult(
                exitCode: process.terminationStatus,
                stdout: stdoutBox.get(),
                stderr: stderrBox.get()
            )
        )
    }

    /// Returns a child environment forcing POSIX `C` numeric formatting so tools such as `/bin/ps`
    /// emit dot-delimited decimals across all macOS system locales.
    public static func posixLocaleEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var env = base
        env["LC_ALL"] = "C"
        env["LC_NUMERIC"] = "C"
        return env
    }

    /// Guards against signaling invalid, init/launchd, process-group, or self PIDs.
    public static func isSafeTargetPid(_ pid: Int, currentPid: Int = Int(getpid())) -> Bool {
        pid > 1 && pid != currentPid
    }
}
