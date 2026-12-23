# 02 — Design Decisions

## Goal

Make unsafe Git shell execution impossible through the Git layer, with the smallest new
abstraction.

## Architecture

```mermaid
flowchart TD
    OP[Git operations: GitClient extensions, GitConfigClient]
    ARG[Argument arrays]
    RUN[GitProcessRunner]
    RES[GitExecutableResolver]
    PROC[Foundation.Process]
    OUT[stdout pipe]
    ERR[stderr pipe]
    PARSE[Status/branch/log parsers]
    ERRORS[GitClientError mapping]

    OP --> ARG --> RUN
    RES --> RUN
    RUN --> PROC
    PROC --> OUT
    PROC --> ERR
    RUN --> PARSE
    RUN --> ERRORS
```

Responsibilities:
1. **Operation construction** stays in the existing Git extensions. They build `[String]` arguments.
2. **Process execution** is `GitProcessRunner`.
3. **Executable resolution** is `GitExecutableResolver`.
4. **Output parsing** stays in the existing parsers.
5. **Error mapping** stays in `GitClient.GitClientError` and `SourceControlManager` alert handling.

## Executable resolution

Strategy, in order:
1. `CODEEDIT_GIT_EXECUTABLE` environment override, if it points to an executable file.
2. Each non-empty `PATH` component, in order, looking for `git`.
3. Common fallback locations: `/usr/bin/git`, `/opt/homebrew/bin/git`, `/usr/local/bin/git`.

Rationale:
- Searching `PATH` first matches the previous login-shell behavior and supports Homebrew and
  Xcode Command Line Tools.
- Fallbacks handle Finder-launched apps with a minimal `PATH`.
- No shell is used to resolve the executable.
- If resolution fails, execution throws `gitExecutableNotFound`; there is no shell fallback.
- The directory containing the resolved executable is prepended to the child `PATH` so Git's
  helper programs remain reachable.

Limitations:
- Sandbox file access can make a candidate unusable even if it exists.
- A `git` shim may exist without Command Line Tools; `Process.run()` then fails with a clear
  `processLaunchFailed` error.
- The environment override is intentionally available for tests and advanced users.

## Argument representation

`[String]`, one element per Git argument. No escaping is performed anywhere.
Examples:
- commit: `["commit", "--message", message]`
- stage: `["add", "--"] + paths`
- branch: `["checkout", "-b", target, source]`
- config: `["config", key, value]`

The `--` separator is used for path-taking commands (`add`, `reset`, `restore`).

## Working directory

`Process.currentDirectoryURL = directoryURL`.
Before launch, the directory is checked with `FileManager.fileExists(atPath:isDirectory:)`.
Missing or non-directory paths throw `invalidWorkingDirectory`.
No command contains `cd`.

For global Git configuration, the working directory is the user's home directory because no
repository is involved.

## Output capture

- Separate `Pipe` objects for stdout and stderr.
- Both pipes are read concurrently on background queues before waiting for exit, preventing pipe
  buffer deadlocks.
- The parent's write ends are closed immediately after launch so readers receive EOF.
- Results are decoded as UTF-8 with replacement (`String(decoding:as:)`), so arbitrary file names
  do not throw.
- The buffered API returns `Result(stdout, stderr, terminationStatus)`.
- The streaming API yields lines from both streams (preserving clone progress, which Git writes to
  stderr) and keeps a bounded stderr tail for the failure error.

## Error mapping

`GitClientError` gains:
- `gitExecutableNotFound`
- `invalidWorkingDirectory(String)`
- `processLaunchFailed(String)`
- `commandFailed(exitCode: Int32, stderr: String, stdout: String)`

Rules:
- Nonzero status throws. It is never converted to an empty success.
- `not a git repository` and `No remote configured` keep their specific legacy errors.
- Other nonzero commands throw `commandFailed` with exit code and both streams.
- `git config <missing key>` (exit 1, empty output) returns `nil`, because "not set" is normal.
- `git config --unset <missing key>` (exit 5) is treated as an idempotent success.
- Launch failures are distinct from Git command failures.

## Process lifecycle and cancellation

- `withTaskCancellationHandler` wraps launch and wait.
- A small `GitProcessHandle` stores a cancellation flag and calls `Process.terminate()` (SIGTERM)
  when the task is cancelled.
- If cancellation happens before launch completes, the flag is checked immediately after launch.
- The termination handler resumes a continuation exactly once.
- Readers are joined with a continuation-backed `DispatchGroup.notify`.
- No process is left un-waited on the normal path.
- Limitation: SIGTERM is sent only to the Git process, not an escalation to SIGKILL, and not to a
  process group. A Git process that ignores SIGTERM can delay cancellation.

## Environment

The child inherits the app environment with these deliberate overrides:
- `GIT_PAGER=cat` prevents a pager from holding the pipe.
- `GIT_TERMINAL_PROMPT=0` prevents an invisible credential prompt from hanging. Credential helpers
  and SSH agents still work.
- `PATH` gets the resolved Git directory prepended if absent.

No `GIT_DIR`, `GIT_WORK_TREE` or other repository-selecting variable is injected or removed.

## Streaming

`GitProcessRunner.stream` is used only by clone. It:
- uses the same process construction and executable resolution;
- reads stdout/stderr concurrently;
- splits on CR, LF or CRLF with a per-stream buffer;
- yields lines in arrival order;
- finishes with an error carrying the exit code and stderr tail on nonzero status;
- terminates the process when the stream's consumer cancels.

## Rejected alternatives

| Alternative | Why rejected |
|---|---|
| Keep `zsh` and improve quoting | Still shell-interpreted; one quoting mistake reopens the hole |
| Use `sh -c` with a fixed script | Same class of risk; requirement forbids it |
| Add a generic process framework | Out of scope and unnecessary |
| Add libgit2/SwiftGit2 | New dependency, forbidden, and much larger change |
| Hardcode `/usr/bin/git` | Breaks Homebrew/Xcode-CLT variations on some machines |
| Merge stdout/stderr for all commands | Loses error detail; separate pipes are required |
| Throw on every nonzero config read | A missing config key is not an error |
| Run Git in a login shell to get PATH | Reintroduces the shell and user rc files |

## Files

New:
- `CodeEdit/Features/SourceControl/Client/GitProcessRunner.swift`

Modified:
- `GitClient.swift`
- `GitClient+Clone.swift`, `+Branches.swift`, `+Commit.swift`, `+CommitHistory.swift`,
  `+Fetch.swift`, `+Initiate.swift`, `+Pull.swift`, `+Push.swift`, `+Remote.swift`,
  `+Stash.swift`, `+Status.swift`, `+Validate.swift`
- `GitConfigClient.swift`, `GitConfigExtensions.swift`
- `SourceControlManager.swift`
- `GitCloneViewModel.swift`, `GitCheckoutBranchViewModel.swift`
- `SourceControlPullView.swift`, `SourceControlGitView.swift`,
  `SourceControlGeneralView.swift`, `IgnorePatternModel.swift`
- `CodeEditTests/Features/SourceControl/GitClientTests.swift`

No UI behavior is intentionally changed.
