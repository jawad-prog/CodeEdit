# 10 — Git and Source Control

Status: VERIFIED from app source. Git behavior itself is the external `git` executable.

## How Git commands actually run

There is no libgit2 or Git framework dependency. `GitClient` runs the system `git` through the app's shell client:

```swift
// GitClient.swift
internal func run(_ command: String) async throws -> String {
    let output = try shellClient.run(generateCommand(command))
    return try processCommonErrors(output)
}

private func generateCommand(_ command: String) -> String {
    "cd \(directoryURL.relativePath.escapedDirectory());git \(command)"
}
```

`ShellClient` (`Utils/ShellClient/Models/ShellClient.swift`) launches:

```
/bin/zsh -lic "<command>"
```

It is an interactive login shell so the user's `zshrc` and profile are sourced. This matters for
`PATH`, credential helpers and aliases. Standard output and standard error share one pipe.

Live output uses `runLive`/`runAsync`, which read the pipe through `readabilityHandler` and yield
lines as an `AsyncThrowingStream`.

Error translation (`processCommonErrors`):
- `fatal: not a git repository` → `GitClientError.notGitRepository`
- `fatal: No remote configured` → `.noRemoteConfigured`
- other `fatal:` prefix → `.outputError(output)`

## GitClient

File: `Features/SourceControl/Client/GitClient.swift`.

```swift
class GitClient {
    let directoryURL: URL
    let shellClient: ShellClient
    private let configClient: GitConfigClient
}
```

Operation extensions:

| File | Operations |
|---|---|
| `GitClient+Validate.swift` | `git rev-parse --is-inside-work-tree` |
| `GitClient+Initiate.swift` | `git init` |
| `GitClient+Status.swift` | `git status -z --porcelain=2 -u`; discard changes (`git restore`) |
| `GitClient+Branches.swift` | List/create/rename/delete/checkout branches |
| `GitClient+Clone.swift` | `git clone <url> <path> --progress` with parsed progress |
| `GitClient+Commit.swift` | Stage, unstage, commit |
| `GitClient+CommitHistory.swift` | Log and changed files per commit |
| `GitClient+Fetch.swift` | Fetch |
| `GitClient+Pull.swift` | Pull, with remote/branch/rebase options |
| `GitClient+Push.swift` | Push, upstream/force/tags options |
| `GitClient+Remote.swift` | List/add/remove remotes |
| `GitClient+Stash.swift` | Stash list/apply/delete |
| `GitConfigClient.swift` | Read/write git config values |

## Status parsing

`GitClient+Status.swift` parses porcelain v2 with NUL separators. It handles:
- ordinary changes (`1`)
- renamed/copied (`2`)
- unmerged (`u`)
- untracked (`?`)
- ignored/header (`!`, `#`)

Each entry becomes `GitChangedFile(status:stagedStatus:fileURL:originalFilename:)`. The parser is
performance-sensitive and deliberately borrows the output string to avoid copies.

The UI uses the status for:
- file icons in the project navigator (`CEWorkspaceFile.gitStatus`)
- source-control changed-file lists
- staging/unstaging state

Unmerged changes are parsed but the manager currently drops them
(`refreshAllChangedFiles` has a TODO).

## SourceControlManager

File: `Features/SourceControl/SourceControlManager.swift`.
It is an `ObservableObject` created per workspace by `WorkspaceDocument.initWorkspaceState`.

Published state:
- `changedFiles: [GitChangedFile]`
- `currentBranch: GitBranch?`
- `branches: [GitBranch]`
- `remotes: [GitRemote]`
- `stashEntries: [GitStashEntry]`
- `numberOfUnsyncedCommits: (ahead, behind)`
- `isGitRepository: Bool`
- sheet and alert booleans (`pushSheetIsPresented`, `pullSheetIsPresented`,
  `fetchSheetIsPresented`, `stashSheetIsPresented`, `addExistingRemoteSheetIsPresented`,
  `discardAllAlertIsPresented`, and "no changes" alerts)
- operation options (`operationBranch`, `operationRemote`, `operationRebase`, `operationForce`,
  `operationIncludeTags`, `switchToBranch`)

`SourceControlManager+GitClient.swift` wraps the client and refreshes state after mutations:
`validate`, `fetch`, `refreshCurrentBranch`, `refreshBranches`, `checkoutBranch`, `newBranch`,
`renameBranch`, `deleteBranch`, `deleteStashEntry`, `applyStashEntry`, `stashChanges`,
`deleteRemote`, `discardChanges`, `discardAllChanges`, `refreshAllChangedFiles`,
`getCommitChangedFiles`, `commit`, `add`, `reset`, `refreshNumberOfUnsyncedCommits`, `addRemote`,
`refreshRemotes`, `refreshAllRemotesBranches`, `refreshStashEntries`, `pull`, `push`, `initiate`.

`refreshStatusInFileManager()` maps changed files onto cached `CEWorkspaceFile`s and notifies
observers. This is how Git badges appear in the project tree.

## Filesystem-driven refresh

`CEWorkspaceFileManager+DirectoryEvents.handleGitEvents` watches `.git` through FSEvents:
- Any non-`.git` change or `.git/index` change → refresh changed files.
- `.git/refs/stash` → refresh stash.
- `.git/refs/heads` → refresh branches.
- `.git/HEAD` → refresh current branch.
- `.git/config` → refresh remotes.
- `.git` created/removed → revalidate repository.

This is gated by `sourceControl.general.sourceControlIsEnabled` and `refreshStatusLocally`.

## Source control UI

- Navigator: `SourceControlNavigatorView` with three sections when the folder is a repository:
  Changes, History, Repository. If it is not a repository, it offers "Initialize".
- Changes: `SourceControlNavigatorChangesView` (commit message, staged/unstaged lists, sync
  controls, no-remotes view).
- History: `SourceControlNavigatorHistoryView`, commit list and details.
- Repository: `SourceControlNavigatorRepositoryView` with outline groups for branches/remotes/
  stashes and a context menu.
- Toolbar: `ToolbarBranchPicker` hosts a branch menu.
- Sheets: push, pull, fetch, stash, add remote, switch branch
  (`WorkspaceSheets.swift`, `SourceControl/Views/*`).
- Clone: `GitCloneView` and `GitCheckoutBranchView` with view models that consume live clone
  progress.

The navigator also polls `fetch()` every 10 seconds while visible if
`fetchRefreshServerStatus` is enabled (`SourceControlNavigatorView.swift` lines 21-32).

## Accounts and authentication

`Features/SourceControl/Accounts/` contains API clients and models for:
- GitHub (including GitHub Enterprise), GitLab (including self-hosted), Bitbucket Cloud/Server.
- `SourceControlAccount` (Codable) stores id, name, description, provider, server URL,
  protocol (HTTPS/SSH), SSH key string and token validity.
- Accounts are stored in `SettingsData.accounts.sourceControlAccounts.gitAccounts`
  (global `settings.json`).
- Personal access tokens are entered in `AccountsSettingsSigninView` and stored in the
  **Keychain** via `CodeEditKeychain`. The key used is currently always
  `github_<username>_enterprise`, regardless of provider
  (`AccountsSettingsSigninView.swift` line 228).
- API requests use `URLSession` (`GitURLSession`/`GitRouter`) with the token in a header.
- OAuth configuration types (`GitHubOAuthConfiguration`, `GitLabOAuthConfiguration`,
  `BitBucketOAuthConfiguration`) can build authorization URLs and exchange codes, but the
  sign-in UI in this checkout uses personal access tokens, not the OAuth flow.
- SSH keys are edited in `AccountsSettingsDetailsView` and stored as strings in settings. They
  are public-key text (validated against an `ssh-rsa|dss|ed25519` pattern), not private keys.

Important boundary: the stored account tokens are used for provider **API** calls (repository
lists, user info, and the Feedback issue creator). No code was found that injects those tokens
into the `git` child process. Git authentication for clone/push/pull therefore depends on the
user's own git credential helper, SSH agent or shell configuration.

## GitHub/GitLab/Bitbucket model usage

- `GitHubUserRouter`, `GitHubRepositoryRouter`, `GitHubIssueRouter`,
  `GitHubPullRequestRouter`, `GitHubGistRouter`, `GitHubReviewsRouter`, `GitHubRouter`.
- `GitLabProjectRouter`, `GitLabUserRouter`, `GitLabCommitRouter`, `GitLabOAuthRouter`.
- `BitBucketRepositoryRouter`, `BitBucketUserRouter`, `BitBucketTokenRouter`,
  `BitBucketOAuthRouter`.
- Model types cover users, repositories, commits, issues, pull requests, reviews, comments,
  gists and events.

These are mostly UI/account-supporting models. The actual repository operations go through the
CLI.

## Error handling

- `GitClientError` carries a human-readable `description`.
- `SourceControlManager.showAlertForError` handles `GitClientError`, `LocalizedError`
  (including failure reason and recovery suggestion) or falls back to `localizedDescription`,
  then shows an `NSAlert` on the main actor.
- Many call sites use `try?` and silently default to empty state (branches, remotes, stash).
- The source-control navigator's fetch loop swallows errors with a TODO.

## Summary

Git support is a CLI-backed implementation with a parsed, typed Swift layer and a substantial
AppKit/SwiftUI front end. It does not embed a Git engine. Provider APIs are separate from Git
operations, and the two are not connected for credential injection.
