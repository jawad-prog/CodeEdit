//
//  GitProcessRunner.swift
//  CodeEdit
//
//  Created as part of M1 Git process hardening.
//

import Foundation

/// Resolves the `git` executable without invoking a shell.
///
/// Resolution order:
/// 1. `CODEEDIT_GIT_EXECUTABLE`, if it points to an executable file.
/// 2. Each non-empty `PATH` component, in order, looking for `git`.
/// 3. Common installation locations used by macOS, Homebrew on Apple Silicon and Homebrew on Intel.
enum GitExecutableResolver {
    /// Environment variable that overrides Git executable resolution. Intended for tests and advanced users.
    static let overrideEnvironmentKey = "CODEEDIT_GIT_EXECUTABLE"

    /// Checked only after the user's `PATH`, to preserve the shell's previous preference order.
    private static let fallbackPaths = [
        "/usr/bin/git",
        "/opt/homebrew/bin/git",
        "/usr/local/bin/git"
    ]

    /// Finds an executable `git` without launching a process.
    /// - Parameter environment: Environment to search. Defaults to the current process environment.
    /// - Returns: The executable URL, or `nil` if none was found.
    static func resolve(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        let fileManager = FileManager.default

        if let override = environment[overrideEnvironmentKey], !override.isEmpty,
           fileManager.isExecutableFile(atPath: override) {
            return URL(fileURLWithPath: override)
        }

        let pathCandidates = (environment["PATH"] ?? "")
            .split(separator: ":", omittingEmptySubsequences: true)
            .map { URL(fileURLWithPath: String($0), isDirectory: true).appendingPathComponent("git") }

        var seenPaths = Set<String>()
        for candidate in pathCandidates + fallbackPaths.map({ URL(fileURLWithPath: $0) }) {
            guard seenPaths.insert(candidate.path).inserted else { continue }
            if fileManager.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }

        return nil
    }
}

/// Runs Git commands directly through `Foundation.Process`.
///
/// This type intentionally has no shell fallback. Arguments are passed as an array, stdout and stderr
/// are captured separately, and the real termination status is returned.
final class GitProcessRunner {
    /// Output of a completed Git process.
    struct Result {
        let stdout: String
        let stderr: String
        let terminationStatus: Int32

        var isSuccess: Bool { terminationStatus == 0 }

        /// The error used when a command exits unsuccessfully.
        var failureError: GitClient.GitClientError {
            .commandFailed(exitCode: terminationStatus, stderr: stderr, stdout: stdout)
        }
    }

    /// Working directory for every command run by this instance.
    let directoryURL: URL
    /// Resolved Git executable, or `nil` if Git was not found.
    let executableURL: URL?

    /// Creates a runner.
    /// - Parameters:
    ///   - directoryURL: Repository (or config) working directory.
    ///   - executableURL: Explicit executable. Pass `nil` to model a missing Git installation.
    init(directoryURL: URL, executableURL: URL? = GitExecutableResolver.resolve()) {
        self.directoryURL = directoryURL
        self.executableURL = executableURL
    }

    // MARK: - Buffered Execution

    /// Runs Git and waits for it to exit.
    /// - Parameter arguments: Arguments, one element per Git argument.
    /// - Returns: Captured stdout, stderr and exit status.
    /// - Throws: ``GitClient/GitClientError`` for missing executables, invalid directories, launch
    ///           failures, or cancellation.
    // swiftlint:disable:next function_body_length
    func run(_ arguments: [String]) async throws -> Result {
        if Task.isCancelled {
            throw CancellationError()
        }

        let (process, stdoutPipe, stderrPipe) = try makeProcess(arguments: arguments)
        let collector = GitOutputCollector()
        let readers = DispatchGroup()

        startReading(stdoutPipe.fileHandleForReading, group: readers) { collector.setStdout($0) }
        startReading(stderrPipe.fileHandleForReading, group: readers) { collector.setStderr($0) }

        let exitState = GitProcessExitState()
        process.terminationHandler = { process in
            exitState.resume(status: process.terminationStatus)
        }
        let handle = GitProcessHandle(process: process)

        return try await withTaskCancellationHandler {
            do {
                try process.run()
            } catch {
                try? stdoutPipe.fileHandleForWriting.close()
                try? stderrPipe.fileHandleForWriting.close()
                await readers.waitAsync()
                throw GitClient.GitClientError.processLaunchFailed(error.localizedDescription)
            }

            handle.didLaunch()
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()

            let status = await exitState.wait()
            await readers.waitAsync()

            if Task.isCancelled {
                throw CancellationError()
            }

            return Result(
                stdout: collector.stdout,
                stderr: collector.stderr,
                terminationStatus: status
            )
        } onCancel: {
            handle.requestCancel()
        }
    }

    // MARK: - Streaming Execution

    /// Runs Git and yields output lines as they arrive.
    ///
    /// Both stdout and stderr are read. Clone progress is written by Git to stderr, so merging the
    /// two streams at the consumer is required to preserve the existing progress UI.
    /// - Parameter arguments: Arguments, one element per Git argument.
    /// - Returns: A stream of lines. Finishes with ``GitClient/GitClientError`` on nonzero exit.
    // swiftlint:disable:next function_body_length
    func stream(_ arguments: [String]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let processAndPipes: (Process, Pipe, Pipe)

            do {
                processAndPipes = try makeProcess(arguments: arguments)
            } catch {
                continuation.finish(throwing: error)
                return
            }

            let (process, stdoutPipe, stderrPipe) = processAndPipes

            let readers = DispatchGroup()
            let stderrTail = GitLineTail(limit: 8_192)

            startReadingLines(stdoutPipe.fileHandleForReading, group: readers) { line in
                continuation.yield(line)
            }
            startReadingLines(stderrPipe.fileHandleForReading, group: readers) { line in
                stderrTail.append(line)
                continuation.yield(line)
            }

            let handle = GitProcessHandle(process: process)
            process.terminationHandler = { process in
                let status = process.terminationStatus
                readers.notify(queue: .global(qos: .userInitiated)) {
                    if status == 0 {
                        continuation.finish()
                    } else {
                        continuation.finish(
                            throwing: GitClient.GitClientError.commandFailed(
                                exitCode: status,
                                stderr: stderrTail.value,
                                stdout: ""
                            )
                        )
                    }
                }
            }

            do {
                try process.run()
            } catch {
                try? stdoutPipe.fileHandleForWriting.close()
                try? stderrPipe.fileHandleForWriting.close()
                continuation.finish(
                    throwing: GitClient.GitClientError.processLaunchFailed(error.localizedDescription)
                )
                return
            }

            handle.didLaunch()
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()

            continuation.onTermination = { _ in
                handle.requestCancel()
            }
        }
    }

    // MARK: - Process Construction

    private func makeProcess(arguments: [String]) throws -> (Process, Pipe, Pipe) {
        guard let executableURL else {
            throw GitClient.GitClientError.gitExecutableNotFound
        }

        var isDirectory: ObjCBool = false
        let directoryPath = directoryURL.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: directoryPath, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw GitClient.GitClientError.invalidWorkingDirectory(directoryPath)
        }

        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.currentDirectoryURL = directoryURL
        process.environment = childEnvironment
        process.standardInput = FileHandle.nullDevice

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        return (process, stdoutPipe, stderrPipe)
    }

    /// Environment for Git. Inherits the app environment, but prevents pagers and invisible prompts
    /// from holding the process open.
    private var childEnvironment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_PAGER"] = "cat"
        environment["GIT_TERMINAL_PROMPT"] = "0"

        if let executableURL {
            let gitDirectory = executableURL.deletingLastPathComponent().path(percentEncoded: false)
            var pathComponents = (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
                .split(separator: ":", omittingEmptySubsequences: true)
                .map(String.init)
            if !pathComponents.contains(gitDirectory) {
                pathComponents.insert(gitDirectory, at: 0)
                environment["PATH"] = pathComponents.joined(separator: ":")
            }
        }

        return environment
    }

    // MARK: - Pipe Readers

    private func startReading(
        _ handle: FileHandle,
        group: DispatchGroup,
        consumer: @escaping @Sendable (Data) -> Void
    ) {
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = handle.readDataToEndOfFile()
            consumer(data)
            group.leave()
        }
    }

    private func startReadingLines(
        _ handle: FileHandle,
        group: DispatchGroup,
        onLine: @escaping @Sendable (String) -> Void
    ) {
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            var buffer = Data()

            while true {
                let data = handle.availableData
                if data.isEmpty { break }
                buffer.append(data)

                while let newline = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                    let lineData = buffer[buffer.startIndex..<newline]
                    var nextIndex = buffer.index(after: newline)
                    // Treat CRLF as one line ending.
                    if buffer[newline] == 0x0D,
                       nextIndex < buffer.endIndex,
                       buffer[nextIndex] == 0x0A {
                        nextIndex = buffer.index(after: nextIndex)
                    }
                    buffer.removeSubrange(buffer.startIndex..<nextIndex)
                    if !lineData.isEmpty {
                        onLine(String(decoding: lineData, as: UTF8.self))
                    }
                }
            }

            if !buffer.isEmpty {
                onLine(String(decoding: buffer, as: UTF8.self))
            }
            group.leave()
        }
    }
}

// MARK: - Helper Types

/// Thread-safe holder for the exit status of a process.
private final class GitProcessExitState: @unchecked Sendable {
    private let lock = NSLock()
    private var status: Int32?
    private var continuation: CheckedContinuation<Int32, Never>?

    func resume(status: Int32) {
        lock.lock()
        if let continuation {
            self.continuation = nil
            lock.unlock()
            continuation.resume(returning: status)
        } else {
            self.status = status
            lock.unlock()
        }
    }

    func wait() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let status {
                lock.unlock()
                continuation.resume(returning: status)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }
    }
}

/// Thread-safe stdout/stderr storage filled by the pipe readers.
private final class GitOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()

    func setStdout(_ data: Data) {
        lock.lock()
        stdoutData = data
        lock.unlock()
    }

    func setStderr(_ data: Data) {
        lock.lock()
        stderrData = data
        lock.unlock()
    }

    var stdout: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: stdoutData, as: UTF8.self)
    }

    var stderr: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: stderrData, as: UTF8.self)
    }
}

/// Bounded stderr tail used for streaming errors.
private final class GitLineTail: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var lines: [String] = []
    private var size = 0

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        lines.append(line)
        size += line.utf8.count + 1
        while size > limit, lines.count > 1 {
            size -= lines.removeFirst().utf8.count + 1
        }
    }

    var value: String {
        lock.lock()
        defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }
}

/// Sendable wrapper around a process for cancellation callbacks.
private final class GitProcessHandle: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var cancelRequested = false

    init(process: Process) {
        self.process = process
    }

    func requestCancel() {
        lock.lock()
        cancelRequested = true
        let shouldTerminate = process.isRunning
        lock.unlock()

        if shouldTerminate {
            process.terminate()
        }
    }

    func didLaunch() {
        lock.lock()
        let shouldTerminate = cancelRequested
        lock.unlock()

        if shouldTerminate, process.isRunning {
            process.terminate()
        }
    }
}

private extension DispatchGroup {
    /// Awaits all group work without blocking the cooperative thread pool.
    func waitAsync() async {
        await withCheckedContinuation { continuation in
            notify(queue: .global(qos: .userInitiated)) {
                continuation.resume()
            }
        }
    }
}
