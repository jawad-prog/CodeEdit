//
//  GitConfigClient.swift
//  CodeEdit
//
//  Created by Austin Condiff on 10/31/24.
//

import Foundation

/// A client for managing Git configuration settings.
/// Provides methods for reading and writing Git configuration values at both
/// project and global levels.
///
/// Commands are executed directly through ``GitProcessRunner``; no shell is involved.
final class GitConfigClient {
    private let runner: GitProcessRunner

    /// Initializes a new GitConfigClient.
    /// - Parameters:
    ///   - projectURL: The project directory URL (if any).
    ///   - runner: Custom process runner, used by tests. Defaults to a runner for the project or home directory.
    init(projectURL: URL? = nil, runner: GitProcessRunner? = nil) {
        let directory = projectURL ?? FileManager.default.homeDirectoryForCurrentUser
        self.runner = runner ?? GitProcessRunner(directoryURL: directory)
    }

    /// Runs a Git configuration command.
    /// - Parameters:
    ///   - arguments: Arguments after `git config [--global]`.
    ///   - global: Whether to apply the command globally.
    /// - Returns: The process result.
    private func runConfigCommand(
        _ arguments: [String],
        global: Bool
    ) async throws -> GitProcessRunner.Result {
        var gitArguments = ["config"]
        if global {
            gitArguments.append("--global")
        }
        gitArguments.append(contentsOf: arguments)
        return try await runner.run(gitArguments)
    }

    /// Retrieves a Git configuration value.
    /// - Parameters:
    ///   - key: The configuration key to retrieve.
    ///   - global: Whether to retrieve the value globally or locally.
    /// - Returns: The value as a type conforming to `GitConfigRepresentable`, or `nil` when unset.
    func get<T: GitConfigRepresentable>(key: String, global: Bool = false) async throws -> T? {
        let result = try await runConfigCommand([key], global: global)

        if result.isSuccess {
            return T(configValue: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // `git config <key>` exits 1 with no output when the key does not exist.
        if result.terminationStatus == 1 && result.stdout.isEmpty && result.stderr.isEmpty {
            return nil
        }

        throw result.failureError
    }

    /// Sets a Git configuration value. An empty value unsets the key.
    /// - Parameters:
    ///   - key: The configuration key to set.
    ///   - value: The value to set.
    ///   - global: Whether to set the value globally or locally.
    func set<T: GitConfigRepresentable>(key: String, value: T, global: Bool = false) async {
        let shouldUnset: Bool
        if let boolValue = value as? Bool {
            shouldUnset = !boolValue
        } else if let stringValue = value as? String {
            shouldUnset = stringValue.isEmpty
        } else {
            shouldUnset = false
        }

        let arguments = shouldUnset ? ["--unset", key] : [key, value.asConfigValue]

        do {
            let result = try await runConfigCommand(arguments, global: global)
            if result.isSuccess {
                return
            }

            // `git config --unset` exits 5 when the key is already absent. Treat it as idempotent.
            if shouldUnset && result.terminationStatus == 5 {
                return
            }

            print("Failed to set \(key): \(result.failureError.description)")
        } catch {
            print("Failed to set \(key): \(error)")
        }
    }
}
