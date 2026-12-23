# 01 — Independent Code Review

Review of the uncommitted M1 diff at HEAD `fa2aebd8` on branch
`m1-git-process-hardening`. No compiler, SwiftLint or macOS runtime was available on this Linux
host. The review is source-level only.

## Scope reviewed

- `CodeEdit/Features/SourceControl/Client/GitProcessRunner.swift` (new)
- `GitClient.swift` and all migrated `GitClient+*.swift` extensions
- `GitConfigClient.swift`, `GitConfigExtensions.swift`
- `SourceControlManager.swift`
- Clone/checkout view models
- Git-config consumers in Source Control settings
- `CodeEditTests/Features/SourceControl/GitClientTests.swift`
- Xcode target membership

## Method

1. Re-read the M1 plan, inventory, design, test plan and report.
2. Diffed every modified file against `fa2aebd8`.
3. Searched for `/bin/zsh`, `/bin/bash`, `sh -c`, `zsh -c`, `run("`, `cd`, `git ` command strings,
   `shellClient:` and `Process()` in Git code.
4. Traced `SourceControlManager → GitClient → GitProcessRunner → Process`.
5. Traced clone streaming separately.
6. Inspected the project's synchronized groups and exception sets for target membership.
7. Reviewed tests for isolation, destructive actions and assertion quality.

## Findings

### M1-REV-01 · Streaming line splitting missed carriage returns

- Classification: **Confirmed defect**
- Severity: Medium (clone progress)
- Evidence: `GitProcessRunner.startReadingLines` originally split only on `0x0A`.
  `ShellClient.runAsync`, the behavior being replaced, used `split(whereSeparator: \.isNewline)`,
  which also splits on `\r`. Git progress updates commonly use `\r`.
- Impact: progress lines could accumulate into one oversized line and break clone progress.
- Resolution: **Fixed.** The reader now splits on CR, LF and CRLF.
- Remaining validation: clone progress on macOS.

### M1-REV-02 · Unused logger in the new runner

- Classification: Confirmed cleanup
- Severity: Low
- Evidence: `GitProcessRunner` declared a `Logger` that was never used, with an `OSLog` import.
- Resolution: **Fixed.** Both removed.

### M1-REV-03 · Cancellation sends SIGTERM only

- Classification: **Confirmed limitation**
- Severity: Medium
- Evidence: `GitProcessHandle.requestCancel` calls `Process.terminate()`.
- Impact: Git that ignores SIGTERM delays cancellation; child processes are not signalled.
- Not fixed: escalation would require timers and process-group handling, a broader design change.
- Documented in the M1 report and this milestone's remaining-validation document.

### M1-REV-04 · Reader join can wait on inherited pipe descriptors

- Classification: **Confirmed design risk**
- Severity: Medium
- Evidence: `GitProcessRunner.run` awaits both pipe readers after process exit. A grandchild that
  inherited stdout/stderr keeps the write end open.
- Impact: a Git hook or credential helper that daemonizes while holding the pipe can delay the
  command indefinitely.
- Not fixed: would require timeouts and process-group termination.
- Mitigation already present: parent write ends are closed; pager and terminal prompt are disabled.

### M1-REV-05 · Login-shell environment is no longer sourced

- Classification: **Confirmed behavior change**
- Severity: Medium
- Evidence: Git previously ran through `/bin/zsh -lic`; now it inherits the app environment.
- Impact: shell aliases/functions for Git no longer apply; `SSH_AUTH_SOCK`, `PATH` entries or
  credential-helper setup defined only in `.zshrc` may be missing when the app is launched from Finder.
- Not fixed: sourcing a shell would reintroduce the security problem.
- Mitigation: executable resolution searches PATH and common Homebrew/system paths.
- Requires macOS validation with HTTPS and SSH remotes.

### M1-REV-06 · Interactive credential prompting is disabled

- Classification: **Confirmed behavior change**
- Severity: Medium
- Evidence: `GitProcessRunner.childEnvironment` sets `GIT_TERMINAL_PROMPT=0`.
- Impact: terminal prompts cannot hang the GUI, but a user without a credential helper sees an authentication error instead of a prompt.
- Not fixed: deliberate safety choice.
- Requires macOS validation with a private HTTPS remote.

### M1-REV-07 · No shell execution remains in Git paths

- Classification: **Verified in source**
- Evidence: `grep` over `Features/SourceControl` and `Features/Settings/Pages/SourceControlSettings`
  found no `/bin/zsh`, `/bin/bash`, `sh -c`, `zsh -c`, `run("...")` or shell-based `cd`.
- Remaining shell use is terminal/task/CLI-install/package-installer code, all outside M1 scope.

### M1-REV-08 · Arguments remain separate

- Classification: **Verified in source**
- Evidence: commit/stash messages, branch names, remotes, paths and config values are array elements.
  Path commands use `--` (`add`, `reset`, `restore`).

### M1-REV-09 · Output, error and status handling

- Classification: **Verified in source**
- Evidence: separate pipes, concurrent readers, exit-status continuation, launch-failure mapping,
  stderr included in `commandFailed`.
- Limitation: no runtime test has exercised pipe behavior.

### M1-REV-10 · Executable resolution

- Classification: **Verified in source, sandbox behavior unverified**
- Evidence: override, PATH, then Homebrew/system fallbacks; no shell.
- Limitation: `isExecutableFile` can succeed while sandbox execution is denied. Requires packaged-app validation.

### M1-REV-11 · Target membership

- Classification: **Verified**
- Evidence: the project uses `PBXFileSystemSynchronizedRootGroup` for `CodeEdit/` and
  `CodeEditTests/`. The new runner under `CodeEdit/Features/SourceControl/Client/` is included
  automatically. No exception excludes it. The modified test file is already in `CodeEditTests`.

### M1-REV-12 · Compilation and type checking

- Classification: **Unverified**
- Reason: no Swift toolchain or Xcode on this host.
- Required: the macOS workflow.

### M1-REV-13 · `Process.terminate()` race

- Classification: **Unverified / low likelihood**
- Evidence: `requestCancel` checks `isRunning`, unlocks, then calls `terminate()`.
- Impact: the process can exit between the check and the signal. Foundation normally handles terminating an exited process, but this is not proven here.
- Not fixed: the check/signal race is inherent without holding a process lock that Foundation does not expose.

### M1-REV-14 · Detached HEAD branch representation

- Classification: **Not an M1 regression**
- Evidence: `GitClient+Branches.getCurrentBranch` returns an empty-named branch if
  `branch --show-current` is empty.
- Impact: pre-existing behavior, outside the hardening scope.
- Documented, not changed.

### M1-REV-15 · Tests are macOS-only

- Classification: **Unverified here**
- Evidence: the suite uses real `git`, `Process`, PTY-free temp repositories and Swift Testing.
- Required: macOS CI.

### M1-REV-16 · Hook and user-config code execution remains

- Classification: **Expected Git behavior, not an M1 defect**
- Evidence: direct Git execution still honors `.git/hooks`, `core.fsmonitor`,
  `credential.helper`, filters and other configured programs.
- Impact: M1 removes CodeEdit's shell interpolation, not Git's own extensibility. Opening an
  untrusted repository remains a trust decision.

## Review conclusion

No confirmed high-severity M1 code defect was found statically. Two small defects were corrected
(CR line splitting and an unused logger). Remaining findings require macOS execution or are
documented limitations rather than M1 regressions.

The independent review cannot substitute for compilation and tests.
