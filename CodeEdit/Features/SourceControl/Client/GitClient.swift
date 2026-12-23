//
//  GitClient.swift
//  CodeEdit
//
//  Created by Matthijs Eikelenboom on 26/11/2022.
//

import Combine
import Foundation
import OSLog

class GitClient {
    enum GitClientError: LocalizedError {
        case outputError(String)
        case notGitRepository
        case failedToDecodeURL
        case noRemoteConfigured
        // Status parsing
        case statusParseEarlyEnd
        case invalidStatus(_ char: Character)
        case statusInvalidChangeType(_ type: Character)
        // Process execution
        case gitExecutableNotFound
        case invalidWorkingDirectory(String)
        case processLaunchFailed(String)
        case commandFailed(exitCode: Int32, stderr: String, stdout: String)

        var description: String {
            switch self {
            case .outputError(let string):
                return string
            case .notGitRepository:
                return "Not a git repository"
            case .failedToDecodeURL:
                return "Failed to decode URL"
            case .noRemoteConfigured:
                return "No remote configured"
            case .statusParseEarlyEnd:
                return "Invalid status, found end of string too early"
            case .invalidStatus(let char):
                return "Invalid status received: \(char)"
            case .statusInvalidChangeType(let char):
                return "Status invalid change type: \(char)"
            case .gitExecutableNotFound:
                return "The git executable could not be found. Install Git or set " +
                    "\(GitExecutableResolver.overrideEnvironmentKey)."
            case .invalidWorkingDirectory(let path):
                return "The Git working directory does not exist or is not a directory: \(path)"
            case .processLaunchFailed(let message):
                return "Failed to launch Git: \(message)"
            case .commandFailed(let exitCode, let stderr, let stdout):
                let detail = [stderr, stdout]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                return "Git command failed with exit code \(exitCode)\(detail.isEmpty ? "" : ": \(detail)")"
            }
        }

        var errorDescription: String? { description }
    }

    let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "GitClient")

    internal let directoryURL: URL
    internal let runner: GitProcessRunner

    private let configClient: GitConfigClient

    /// Whether a `git` executable can be resolved without launching a process.
    static var isGitAvailable: Bool {
        GitExecutableResolver.resolve() != nil
    }

    /// Creates a Git client for a repository or configuration directory.
    /// - Parameters:
    ///   - directoryURL: Working directory for all commands.
    ///   - executableURL: Explicit Git executable. Pass `nil` to model a missing installation.
    init(directoryURL: URL, executableURL: URL? = GitExecutableResolver.resolve()) {
        self.directoryURL = directoryURL
        let runner = GitProcessRunner(directoryURL: directoryURL, executableURL: executableURL)
        self.runner = runner
        self.configClient = GitConfigClient(projectURL: directoryURL, runner: runner)
    }

    func getConfig<T: GitConfigRepresentable>(key: String) async throws -> T? {
        return try await configClient.get(key: key, global: false)
    }

    func setConfig<T: GitConfigRepresentable>(key: String, value: T) async {
        await configClient.set(key: key, value: value, global: false)
    }

    /// Runs a Git command with arguments passed separately to the process.
    /// - Parameter arguments: One element per Git argument. No shell interpretation is performed.
    /// - Returns: stdout on success.
    /// - Throws: ``GitClientError`` when the executable is missing, the directory is invalid, the
    ///           process fails to launch, or Git exits unsuccessfully.
    internal func run(_ arguments: [String]) async throws -> String {
        let result = try await runner.run(arguments)

        guard result.isSuccess else {
            if result.stderr.contains("not a git repository") {
                throw GitClientError.notGitRepository
            }
            if result.stderr.contains("No remote configured") {
                throw GitClientError.noRemoteConfigured
            }
            throw result.failureError
        }

        return try processCommonErrors(result.stdout)
    }

    internal typealias LiveCommandStream = AsyncThrowingStream<String, Error>

    /// Runs a Git command and streams output lines from stdout and stderr.
    /// - Parameter arguments: One element per Git argument.
    /// - Returns: A line stream that fails on a nonzero exit status.
    internal func runLive(_ arguments: [String]) -> LiveCommandStream {
        return runner.stream(arguments)
    }

    private func processCommonErrors(_ output: String) throws -> String {
        if output.contains("fatal: not a git repository") {
            throw GitClientError.notGitRepository
        }

        if output.contains("fatal: No remote configured") {
            throw GitClientError.noRemoteConfigured
        }

        if output.hasPrefix("fatal:") {
            throw GitClientError.outputError(output)
        }

        return output
    }
}
