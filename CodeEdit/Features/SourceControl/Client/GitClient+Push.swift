//
//  GitClient+Push.swift
//  CodeEdit
//
//  Created by Albert Vinizhanau on 10/20/23.
//

import Foundation

extension GitClient {
    /// Push changes to remote
    func pushToRemote(
        remote: String? = nil,
        branch: String? = nil,
        setUpstream: Bool? = false,
        force: Bool? = false,
        tags: Bool? = false
    ) async throws {
        var arguments = ["push"]
        if let remote, let branch {
            if setUpstream == true {
                arguments.append("--set-upstream")
            }
            if force == true {
                arguments.append("--force")
            }
            if tags == true {
                arguments.append("--tags")
            }
            arguments += [remote, branch]
        }

        let output = try await self.run(arguments)

        if output.contains("rejected") {
            throw GitClientError.outputError(output)
        }
    }
}
