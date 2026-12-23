# 03 — Test Plan

## Environment classification

| Requirement | Class | Available here? |
|---|---|---|
| Read source, grep, inventory | Linux executable | Yes |
| Git history/status | Linux executable | Yes |
| Swift compilation | Requires Xcode + macOS | No |
| `xcodebuild test` unit tests | macOS executable + Xcode | No |
| UI tests | macOS + GUI interaction | No |
| Sandboxed packaged app | Requires packaged application + signing | No |
| Real language server | Requires external services/binaries | No |

No test result is claimed.

## Existing tests preserved

`CodeEditTests/Features/SourceControl/GitClientTests.swift` previously contained only
`statusParseNullAtEnd`. That test is retained unchanged except for the `GitClient` initializer
(which no longer takes a `ShellClient`).

No existing test was removed or weakened.

## Tests added

All tests are in `CodeEditTests/Features/SourceControl/GitClientTests.swift` and use Swift
Testing (`@Suite`, `@Test`, `#expect`, `Issue.record`).

| Test | Requirement covered | Expected result |
|---|---|---|
| `statusParseNullAtEnd` | Existing parser behavior | 2 changed files; trailing NUL handled |
| `missingExecutableThrows` | Missing Git executable | `gitExecutableNotFound` |
| `invalidWorkingDirectoryThrows` | Invalid repository path | `invalidWorkingDirectory` |
| `launchFailureThrows` | Process launch failure | `processLaunchFailed` |
| `nonzeroExitThrowsWithStderr` | Nonzero Git exit + stderr | `commandFailed`, nonzero code, nonempty stderr |
| `noRemoteReturnsNil` | Existing no-remote semantics | `nil`, not a thrown error |
| `nonRepositoryIsReportedAsInvalid` | Missing repository | `validate() == false` |
| `commitMessageIsPassedLiterally` | Spaces, quotes, semicolon, `$`, backticks, newline, command substitution | exact message from `git log`; no canary file |
| `branchNamesArePassedLiterally` | Valid branch name with `$()` and `${IFS}` | current branch equals name; no canary file |
| `filePathsArePassedLiterally` | Spaces, single quote, Unicode, leading hyphen | all files staged |
| `remoteURLIsPassedLiterally` | `$`, backticks, `&`, `?` in URL | remote stored exactly |
| `configValuesArePassedLiterally` | Shell metacharacters in config value | exact value read back; no canary; missing key returns nil |
| `emptyStdoutIsPreserved` | Successful command with no output | empty branch list, no error |
| `largeOutputIsReadCompletely` | Large stdout | all 100 files listed |
| `concurrentCommandsAreIndependent` | Concurrent Git operations | all three complete with expected output |
| `cloneStreamsToCompletion` | Streaming clone path | destination `.git` exists |

## Test data and isolation

- Every test uses the existing `withTempDir` helper, which creates and removes a unique temp
  directory.
- Tests create disposable Git repositories inside the temp directory.
- No test touches the CodeEdit repository, user credentials or production remotes.
- The clone test clones a local temp repository, not a network remote.
- Global Git configuration is not modified; config tests use a local repository config.

## Commands to run on macOS

```bash
cd /path/to/CodeEdit

# Unit/integration tests (includes the new tests)
xcodebuild \
  -project CodeEdit.xcodeproj \
  -scheme CodeEdit \
  -destination 'platform=macOS' \
  -skipPackagePluginValidation \
  -testPlan CodeEditTestPlan \
  test
```

Focused run (Xcode 15+ supports `-only-testing`):

```bash
xcodebuild ... \
  -only-testing:CodeEditTests/GitClientTests \
  test
```

The exact Swift Testing identifier may be `GitClientTests` or a generated suite identifier;
Xcode's test navigator shows it.

## Static checks performed in this environment

| Check | Command (summary) | Result |
|---|---|---|
| No shell left in Git feature code | `grep -rn '/bin/zsh\|/bin/bash\|sh -c\|zsh -c' CodeEdit/Features/SourceControl CodeEdit/Features/Settings/Pages/SourceControlSettings` | No matches |
| No command strings left | `grep -rn 'run("'` over the same paths | No matches |
| No `cd`/`git` command concatenation | `grep -rnE '"(cd \|git \|.*;git )' CodeEdit/Features/SourceControl` | No matches |
| No obsolete interpolation helpers in Git code | `grep -rn 'escapedDirectory\|escapedQuotes' CodeEdit/Features/SourceControl` | No matches |
| Only direct `Process` path in Git code | `grep -rn 'Process' CodeEdit/Features/SourceControl/Client` | Only `GitProcessRunner.swift` |
| All client constructors migrated | `grep -rn 'GitClient(\|GitConfigClient('` | No `shellClient:` arguments remain |
| Brace balance (heuristic) | count `{` vs `}` per modified file | Balanced; the only difference is a literal `@{` in a stash ref string |

These are not compiler checks. They cannot prove type correctness or runtime behavior.

## Tests not executable here

All tests listed above require macOS and Xcode. In addition:
- UI tests require a GUI session.
- Sandbox and app-group tests require a signed, packaged app.
- Real LSP process tests require a language server binary.
- Performance tests require Instruments.

## Expected failures before a fix

- `branchNamesArePassedLiterally` and `commitMessageIsPassedLiterally` would be expected to
  expose shell execution in the old implementation if the payloads were valid.
- `filePathsArePassedLiterally` would fail for the single-quote path in the old implementation.
- `missingExecutableThrows`, `invalidWorkingDirectoryThrows` and `launchFailureThrows` can only
  compile against the new API.

## Residual test risk

- The tests depend on a macOS Git installation and on `/bin/zsh` not being involved.
- `git commit` may honor user-level hooks or configuration in the test environment despite a
  local config; a future test could set `core.hooksPath` to an empty temp directory.
- Clone progress output is not asserted, only completion and the resulting repository.
- Large-output coverage is 100 files, not a multi-megabyte stream.
