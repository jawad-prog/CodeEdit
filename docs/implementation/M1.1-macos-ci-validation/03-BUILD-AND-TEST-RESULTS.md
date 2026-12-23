# 03 — Build and Test Results

Status: **BLOCKED** on GitHub-hosted macOS CI. No workflow run exists yet.

## Run record

| Field | Value |
|---|---|
| Exact commit tested | None. M1 changes are uncommitted on `m1-git-process-hardening` at `fa2aebd8` plus working-tree changes |
| Workflow | `.github/workflows/macos-m1-validation.yml` (prepared, not pushed) |
| Workflow run URL | None |
| Runner operating system | Not executed. Intended: `macos-26` |
| Xcode version | Not executed. Runner default expected 26.x; printed by the workflow |
| Swift version | Not executed. Printed by the workflow |
| Build result | NOT RUN |
| Unit/integration test result | NOT RUN |
| UI test result | NOT RUN |

## Test counts

| Metric | Value |
|---|---|
| M1 tests added | 17 Swift Testing cases in `GitClientTests` |
| Existing unit/integration tests | Not run |
| Passed | 0 (none executed) |
| Failed | 0 (none executed) |
| Skipped | n/a (none executed) |
| Artifact locations | None |

## Static checks performed on this Linux host

| Check | Result |
|---|---|
| No shell invocation remains in Git feature/settings paths | Passed: no `/bin/zsh`, `/bin/bash`, `sh -c`, `zsh -c` |
| No Git command strings remain | Passed: no `run("...")` in `Features/SourceControl` |
| No shell-based `cd` in Git code | Passed |
| No obsolete shell-escaping helpers in Git code | Passed |
| Only one `Process()` in Git code | Passed: `GitProcessRunner.makeProcess` |
| No `shellClient:` arguments remain in Git code/tests | Passed |
| Heuristic brace balance of modified Swift files | Passed; the only count difference is the literal `@{` in a stash ref string |
| `git diff --check` | Passed: no whitespace errors |
| Workflow YAML syntax | Parsed successfully with PyYAML; GitHub schema not validated locally |
| Source compilation | **Not possible**: no Swift toolchain |
| SwiftLint | **Not possible**: not installed |
| Test execution | **Not possible**: no macOS/Xcode |

## What the CI will establish

- Whether the new code compiles against the real macOS SDK.
- Whether target membership is correct.
- Whether the 17 M1 tests pass with real Git.
- Whether existing unit/integration tests still pass.
- Whether the app/test host can launch under ad-hoc signing on a hosted runner.

## What the CI will not establish

- Signed sandbox behavior, app groups, Keychain access groups.
- Finder extension behavior.
- GUI clone progress or source-control UI behavior.
- SSH/HTTPS credential-helper behavior.
- Interactive cancellation behavior.

Those are tracked in `05-REMAINING-NATIVE-VALIDATION.md`.

## Failure handling

If the run fails:
1. Download the `.xcresult` and logs from the workflow artifact.
2. Classify the failure as infrastructure, compilation, unit test or UI test.
3. Fix only M1-related defects.
4. Re-run only within an approved execution budget.
5. Do not suppress failures or skip tests to make the job pass.

No results are claimed before the run happens.
