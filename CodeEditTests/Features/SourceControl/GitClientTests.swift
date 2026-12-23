//
//  GitClientTests.swift
//  CodeEditTests
//
//  Created by Khan Winter on 9/11/25.
//

import Foundation
import Testing
@testable import CodeEdit

@Suite
struct GitClientTests { // swiftlint:disable:this type_body_length
    // MARK: - Helpers

    private func makeRepository(at directory: URL) async throws -> GitClient {
        let client = GitClient(directoryURL: directory)
        _ = try await client.run(["init"])
        _ = try await client.run(["config", "user.name", "CodeEdit Tests"])
        _ = try await client.run(["config", "user.email", "tests@codeedit.app"])
        _ = try await client.run(["config", "core.quotePath", "false"])
        return client
    }

    private func createFile(named name: String, in directory: URL, contents: String = "let value = 1\n") throws -> URL {
        let url = directory.appending(path: name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    // MARK: - Parsing

    @Test
    func statusParseNullAtEnd() throws {
        try withTempDir { dirURL in
            // swiftlint:disable:next line_length
            let string = "1 .M N... 100644 100644 100644 eaef31cfa2a22418c00d7477da0b7151d122681e eaef31cfa2a22418c00d7477da0b7151d122681e CodeEdit/Features/SourceControl/Client/GitClient+Status.swift\01 AM N... 000000 100644 100644 0000000000000000000000000000000000000000 e0f5ce250b32cf6610a284b7a33ac114079f5159 CodeEditTests/Features/SourceControl/GitClientTests.swift\0"
            let client = GitClient(directoryURL: dirURL)
            let status = try client.parseStatusString(string)

            #expect(status.changedFiles.count == 2)
            // No null string at the end
            #expect(status.changedFiles[0].fileURL.lastPathComponent == "GitClient+Status.swift")
            #expect(status.changedFiles[1].fileURL.lastPathComponent == "GitClientTests.swift")
        }
    }

    // MARK: - Process Failures

    @Test
    func executableResolverUsesPathAndOverride() throws {
        try withTempDir { dir in
            let git = dir.appending(path: "git")
            try Data("#!/bin/sh\n".utf8).write(to: git)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: git.path
            )

            #expect(GitExecutableResolver.resolve(environment: ["PATH": dir.path])?.path == git.path)
            #expect(
                GitExecutableResolver.resolve(
                    environment: [
                        "PATH": "/nonexistent",
                        GitExecutableResolver.overrideEnvironmentKey: git.path
                    ]
                )?.path == git.path
            )
        }
    }

    @Test
    func missingExecutableThrows() async throws {
        try await withTempDir { dir in
            let client = GitClient(directoryURL: dir, executableURL: nil)

            do {
                _ = try await client.run(["status"])
                Issue.record("Expected gitExecutableNotFound.")
            } catch let error as GitClient.GitClientError {
                guard case .gitExecutableNotFound = error else {
                    Issue.record("Unexpected error: \(error)")
                    return
                }
            }
        }
    }

    @Test
    func invalidWorkingDirectoryThrows() async throws {
        try await withTempDir { dir in
            let missing = dir.appending(path: "does-not-exist")
            let client = GitClient(
                directoryURL: missing,
                executableURL: URL(fileURLWithPath: "/usr/bin/git")
            )

            do {
                _ = try await client.run(["status"])
                Issue.record("Expected invalidWorkingDirectory.")
            } catch let error as GitClient.GitClientError {
                guard case .invalidWorkingDirectory = error else {
                    Issue.record("Unexpected error: \(error)")
                    return
                }
            }
        }
    }

    @Test
    func launchFailureThrows() async throws {
        try await withTempDir { dir in
            let fakeExecutable = dir.appending(path: "not-git")
            try Data().write(to: fakeExecutable)
            let client = GitClient(directoryURL: dir, executableURL: fakeExecutable)

            do {
                _ = try await client.run(["status"])
                Issue.record("Expected processLaunchFailed.")
            } catch let error as GitClient.GitClientError {
                guard case .processLaunchFailed = error else {
                    Issue.record("Unexpected error: \(error)")
                    return
                }
            }
        }
    }

    @Test
    func nonzeroExitThrowsWithStderr() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)

            do {
                _ = try await client.run(["rev-parse", "--verify", "definitely-not-a-revision"])
                Issue.record("Expected a Git failure.")
            } catch let error as GitClient.GitClientError {
                guard case .commandFailed(let exitCode, let stderr, _) = error else {
                    Issue.record("Unexpected error: \(error)")
                    return
                }
                #expect(exitCode != 0)
                #expect(!stderr.isEmpty)
            }
        }
    }

    @Test
    func noRemoteReturnsNil() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)
            let remoteURL = try await client.getRemoteURL()
            #expect(remoteURL == nil)
        }
    }

    @Test
    func nonRepositoryIsReportedAsInvalid() async throws {
        try await withTempDir { dir in
            let client = GitClient(directoryURL: dir)
            let isValid = await client.validate()
            #expect(!isValid)
        }
    }

    // MARK: - Argument Integrity

    @Test
    func commitMessageIsPassedLiterally() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)
            let canary = dir.appending(path: "commit-canary")
            let message = """
            fix: spaces "quotes" ; semicolon $HOME `echo` $(touch \(canary.path))
            second line
            """

            _ = try await client.run(["commit", "--allow-empty", "--message", message])
            let output = try await client.run(["log", "-1", "--format=%B"])
            #expect(output.trimmingCharacters(in: .newlines) == message)
            #expect(!FileManager.default.fileExists(atPath: canary.path))
        }
    }

    @Test
    func branchNamesArePassedLiterally() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)
            let canary = dir.appending(path: "branch-canary")
            let branch = "feature/$(touch${IFS}branch-canary)"

            _ = try await client.run(["checkout", "-b", branch])
            let current = try await client.getCurrentBranch()

            #expect(current?.name == branch)
            #expect(!FileManager.default.fileExists(atPath: canary.path))
        }
    }

    @Test
    func filePathsArePassedLiterally() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)
            let names = [
                "file with space.txt",
                "quote'file.txt",
                "café.txt",
                "-leading-dash.txt"
            ]

            for name in names {
                _ = try createFile(named: name, in: dir)
            }

            try await client.add(names.map { dir.appending(path: $0) })
            let stagedOutput = try await client.run(["diff", "--cached", "--name-only", "-z"])
            let staged = Set(stagedOutput.split(separator: "\0").map { String($0) })

            for name in names {
                #expect(staged.contains(name))
            }
        }
    }

    @Test
    func remoteURLIsPassedLiterally() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)
            let location = "https://example.com/repo.git?x=$HOME&y=`echo`"

            try await client.addRemote(name: "origin", location: location)
            let remotes = try await client.getRemotes()

            #expect(remotes.first?.fetchLocation == location)
        }
    }

    @Test
    func configValuesArePassedLiterally() async throws {
        try await withTempDir { dir in
            _ = try await makeRepository(at: dir)
            let config = GitConfigClient(projectURL: dir)
            let canary = dir.appending(path: "config-canary")
            let value = "value;$(touch \(canary.path))"

            await config.set(key: "codeedit.test", value: value, global: false)
            let read: String? = try await config.get(key: "codeedit.test", global: false)

            #expect(read == value)
            #expect(!FileManager.default.fileExists(atPath: canary.path))

            let missing: String? = try await config.get(key: "codeedit.missing", global: false)
            #expect(missing == nil)
        }
    }

    // MARK: - Output and Concurrency

    @Test
    func emptyStdoutIsPreserved() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)
            let branches = try await client.getBranches()
            #expect(branches.isEmpty)
        }
    }

    @Test
    func largeOutputIsReadCompletely() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)
            let fileCount = 100

            for index in 0..<fileCount {
                _ = try createFile(named: "file-\(index).txt", in: dir)
            }
            try await client.add([dir])

            let output = try await client.run(["ls-files"])
            #expect(output.split(separator: "\n").count == fileCount)
        }
    }

    @Test
    func concurrentCommandsAreIndependent() async throws {
        try await withTempDir { dir in
            let client = try await makeRepository(at: dir)

            async let first = client.run(["status"])
            async let second = client.run(["branch", "--list"])
            async let third = client.run(["rev-parse", "--is-inside-work-tree"])

            let results = try await (first, second, third)
            #expect(results.2.trimmingCharacters(in: .whitespacesAndNewlines) == "true")
        }
    }

    @Test
    func cloneStreamsToCompletion() async throws {
        try await withTempDir { dir in
            let source = dir.appending(path: "source")
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            let sourceClient = try await makeRepository(at: source)
            _ = try createFile(named: "README.md", in: source, contents: "hello\n")
            try await sourceClient.add([source.appending(path: "README.md")])
            _ = try await sourceClient.run(["commit", "--message", "initial"])

            let destination = dir.appending(path: "destination")
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

            for try await _ in sourceClient.cloneRepository(remoteUrl: source, localPath: destination) {
                // Consume the progress stream.
            }

            #expect(FileManager.default.fileExists(atPath: destination.appending(path: ".git").path))
        }
    }
}
