# 04 — Implementation Report

## Summary

All in-scope Git execution now goes through `Foundation.Process` with an explicit executable,
argument arrays, an explicit working directory, separate stdout/stderr pipes and real
termination-status handling. The `/bin/zsh -lic` path was removed from the Git layer.

No commit, push, merge, rebase, reset, tag or deployment was performed.

## Repository state

| Item | Value |
|---|---|
| Initial branch | `main` |
| Initial HEAD | `fa2aebd86373211c78626074b53ab75010767575` |
| Initial tree | Clean except pre-existing untracked `docs/` |
| Implementation branch | `m1-git-process-hardening` |
| Final HEAD | Unchanged `fa2aebd8` (no commits made) |
| Final tree | Modified/new source files plus untracked docs |

## Files created

- `CodeEdit/Features/SourceControl/Client/GitProcessRunner.swift`
- `docs/implementation/M1-git-process-hardening/00-IMPLEMENTATION-PLAN.md`
- `docs/implementation/M1-git-process-hardening/01-GIT-CALLSITE-INVENTORY.md`
- `docs/implementation/M1-git-process-hardening/02-DESIGN-DECISIONS.md`
- `docs/implementation/M1-git-process-hardening/03-TEST-PLAN.md`
- `docs/implementation/M1-git-process-hardening/04-IMPLEMENTATION-REPORT.md`

## Files modified

Application:
- `CodeEdit/Features/SourceControl/Client/GitClient.swift`
- `.../GitClient+Branches.swift`, `+Clone.swift`, `+Commit.swift`, `+CommitHistory.swift`,
  `+Fetch.swift`, `+Initiate.swift`, `+Pull.swift`, `+Push.swift`, `+Remote.swift`,
  `+Stash.swift`, `+Status.swift`, `+Validate.swift`
- `CodeEdit/Features/SourceControl/Client/GitConfigClient.swift`
- `.../GitConfigExtensions.swift`
- `CodeEdit/Features/SourceControl/SourceControlManager.swift`
- `CodeEdit/Features/SourceControl/Clone/ViewModels/GitCloneViewModel.swift`
- `.../GitCheckoutBranchViewModel.swift`
- `CodeEdit/Features/SourceControl/Views/SourceControlPullView.swift`
- `CodeEdit/Features/Settings/Pages/SourceControlSettings/SourceControlGitView.swift`
- `.../SourceControlGeneralView.swift` (removed an unused client)
- `.../Models/IgnorePatternModel.swift`

Tests:
- `CodeEditTests/Features/SourceControl/GitClientTests.swift`

## Unsafe patterns eliminated

| Pattern | Status |
|---|---|
| `GitClient.generateCommand` building `cd "...";git ...` | Removed |
| `ShellClient` in the Git client | Removed |
| `/bin/zsh -lic` for Git | Removed |
| Shell-quote-only escaping (`escapedDirectory`, `escapedQuotes`) in Git code | Removed |
| Merged stdout/stderr for Git | Replaced with separate pipes |
| Ignored Git exit status | Replaced with explicit status handling |
| `/usr/bin/which git` availability check | Replaced with `GitClient.isGitAvailable` |
| Embedded `cd` for working directory | Replaced with `Process.currentDirectoryURL` |

Remaining `/bin/zsh` uses are outside this milestone: terminal shells, shell integration,
`ShellClient` (used by language-server installation), and the CLI-install helper.

## Git operations migrated

All operations in the inventory use direct execution:

- repository validate/init/status;
- discard file/all changes;
- ahead/behind;
- commit changed files, commit, stage, unstage, history;
- branch list/current/delete/rename/checkout;
- remote list/add/remove/URL;
- fetch/pull/push;
- stash save/pop/list/apply/drop;
- clone (streamed);
- config get/set/unset.

See `01-GIT-CALLSITE-INVENTORY.md` for IDs G-01 to G-32.

## Process execution architecture

```mermaid
flowchart LR
    OP[Git operations] --> ARGS[[String] arguments]
    ARGS --> RUN[GitProcessRunner]
    RES[GitExecutableResolver] --> RUN
    RUN --> P[Foundation.Process]
    P --> OUT[stdout Pipe]
    P --> ERR[stderr Pipe]
    OUT --> RESULT[Result stdout/stderr/status]
    ERR --> RESULT
    RESULT --> MAP[GitClientError]
```

`GitProcessRunner` is the only Git process layer. `GitClient` and `GitConfigClient` share it.

## Executable resolution

Order:
1. `CODEEDIT_GIT_EXECUTABLE` if executable.
2. Non-empty `PATH` entries, in order.
3. `/usr/bin/git`, `/opt/homebrew/bin/git`, `/usr/local/bin/git`.

No shell is used. If none is found, `gitExecutableNotFound` is thrown. The resolved directory is
prepended to the child `PATH`.

## Argument handling

Every value is a separate `String` element:
- commit/stash messages: `["commit", "--message", message]`
- paths: `["add", "--"] + paths`, `["reset", "--"] + paths`,
  `["restore", "--", path]`
- branches/remotes: separate elements
- history: branch and file as separate elements after `--`
- config: key and value as separate elements

No manual shell escaping remains.

## Error handling

`GitClientError` now includes:
- `gitExecutableNotFound`
- `invalidWorkingDirectory(String)`
- `processLaunchFailed(String)`
- `commandFailed(exitCode:stderr:stdout:)`

Behavior:
- Nonzero status throws; it is not converted into empty success.
- `not a git repository` and `No remote configured` keep their specific errors.
- `git config <missing key>` returns nil (exit 1, no output).
- `git config --unset <missing key>` is treated as idempotent (exit 5).
- Launch failure is distinct from command failure.
- stderr is included in command-failure errors.

## Behavior changes (intentional)

1. Git no longer sources the user's interactive login shell. Shell aliases/functions and rc-side
   `PATH` changes no longer affect Git. Executable resolution and the inherited environment
   replace most of that behavior.
2. `GIT_PAGER=cat` and `GIT_TERMINAL_PROMPT=0` are set for Git children.
3. Failures now propagate. Previously many Git errors were silently ignored because the shell
   exit status was never checked.
4. `checkoutBranch` now rethrows unexpected errors instead of only logging them.
5. `String.asConfigValue` no longer adds literal double quotes; quoting was shell syntax, not
   part of the value.
6. Path commands use `--` to stop option parsing.

## Tests added

16 Swift Testing cases in `GitClientTests` covering process failures, nonzero status/stderr,
no-remote mapping, missing repository, commit-message metacharacters, branch-name
metacharacters, file paths (spaces, quote, Unicode, leading hyphen), remote URL metacharacters,
config value metacharacters, empty stdout, large stdout, concurrent commands and streamed clone.

## Tests executed

**None.** There is no Swift toolchain or Xcode on this Linux host. Actual result: not run.

Static checks that were run:
- no `/bin/zsh`, `/bin/bash`, `sh -c` or `zsh -c` in the Git feature/settings paths;
- no `run("...")` command strings in the Git client;
- no `cd`/`git` command concatenation in the Git client;
- no `escapedDirectory`/`escapedQuotes` use in the Git client;
- the only `Process` in Git client code is in `GitProcessRunner.swift`;
- all `GitClient`/`GitConfigClient` constructors migrated away from `shellClient:`;
- heuristic brace balance per modified file.

## Tests not executable in this environment

All new and existing tests. They require:
- macOS 14+;
- Xcode with the macOS SDK;
- a GUI session for UI tests;
- a signed/packaged build for sandbox and app-group checks;
- real language servers for LSP process checks.

Command:
```bash
xcodebuild -project CodeEdit.xcodeproj -scheme CodeEdit \
  -destination 'platform=macOS' -skipPackagePluginValidation \
  -testPlan CodeEditTestPlan test
```

## Remaining risks

1. **No compilation or runtime validation.** Type errors or behavioral regressions may remain.
2. Cancellation sends SIGTERM only; no SIGKILL escalation or process-group termination.
3. If a grandchild process keeps a pipe open, the reader join can wait indefinitely.
4. Executable resolution depends on sandbox access to `PATH` and fallback locations.
5. Disabling terminal prompts changes authentication failure behavior for HTTPS remotes.
6. Global Git config now runs with the home directory as cwd (previously the app cwd).
7. Streaming clone merges stdout/stderr at the consumer for progress compatibility; pipes are
   separate internally.
8. Git hooks and user config can still run arbitrary code during Git operations. Process
   hardening removes *CodeEdit's* shell interpolation, not Git's own hook execution.
9. `World.swift`/`currentWorld` is now unused by Git. It was left in place to avoid unrelated
   cleanup.

## Acceptance criteria

| Criterion | Status |
|---|---|
| Every in-scope Git call site identified | Done — `01-GIT-CALLSITE-INVENTORY.md` |
| Every in-scope Git operation uses direct process execution | Implemented — verified by static search |
| No Git command requires shell interpretation | Implemented — no shell in Git paths |
| User-controlled inputs remain separate arguments | Implemented |
| Paths handled through working directory or safe Git arguments | Implemented (`--` where relevant) |
| Git stdout and stderr preserved | Implemented in `GitProcessRunner.Result` |
| Nonzero exit statuses handled correctly | Implemented |
| Missing executables and invalid directories produce clear errors | Implemented |
| Existing Git functionality preserved | **Blocked**: requires macOS build/test |
| Security regression tests added | Added, not run |
| Existing tests not weakened | Verified by diff |
| No unrelated source changes | Verified by diff (only Git-related files) |
| Final review finds no remaining unsafe Git shell execution | Static review passed |
| Documentation complete | This document set |

## Blockers

- No macOS/Xcode environment to compile and run the test suite.
- No runtime verification of the Process pipe/cancellation behavior.
- No real Git credential/SSH workflow validation.

## Confirmation

No commit, push, merge, rebase, reset, tag or deployment occurred. No M2+ work was started.
