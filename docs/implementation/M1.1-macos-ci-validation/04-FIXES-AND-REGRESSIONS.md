# 04 — Fixes and Regressions

## Fixed during the independent review

| ID | File | Change | Reason |
|---|---|---|---|
| M1-REV-01 | `CodeEdit/Features/SourceControl/Client/GitProcessRunner.swift` | Stream line reader now splits on CR, LF and CRLF | Git progress output uses carriage returns; the previous shell path split on all newline characters |
| M1-REV-02 | Same | Removed an unused `Logger` and the `OSLog` import | Dead code in a new file |
| Test addition | `CodeEditTests/Features/SourceControl/GitClientTests.swift` | Added `executableResolverUsesPathAndOverride` | Covers executable resolution through PATH and the environment override |

No other source change was made in M1.1.

## Confirmed M1 behavior changes (intentional)

These came from M1, not M1.1:

1. Git no longer runs through a login interactive shell. Shell aliases/functions and rc-defined
   environment no longer apply.
2. `GIT_PAGER=cat` and `GIT_TERMINAL_PROMPT=0` are set for Git children.
3. Nonzero Git exits now throw instead of being silently ignored.
4. `checkoutBranch` rethrows unexpected errors instead of only logging.
5. `String.asConfigValue` no longer adds literal quotes.
6. Path commands use `--`.
7. Invalid UTF-8 output is decoded with replacement instead of throwing.

Items 1-3 are the ones most likely to appear as behavioral regressions in manual testing.

## Regressions found

No confirmed regression in source review.

## Regressions that CI or manual testing must look for

| Area | Failure mode | Where it would show |
|---|---|---|
| Signing/test host | App or test bundle fails to launch on hosted runner | `xcodebuild` build/test log |
| Sandbox | Git cannot execute or access the temp repository in the test host | M1 Git tests |
| Branch canary | Git version rejects the test branch name | `branchNamesArePassedLiterally` |
| Remote URL | Git normalizes the URL differently | `remoteURLIsPassedLiterally` |
| Clone stream | Local file URL clone or progress stream fails | `cloneStreamsToCompletion` |
| Concurrency | Sendable/isolation warnings or failures | Build log |
| Credential helper | Private HTTPS remote no longer prompts | Manual macOS validation |
| SSH agent | Missing agent environment in GUI launch | Manual macOS validation |

## Unrelated issues deliberately not fixed

- Detached-HEAD current-branch representation (`GitClient+Branches.getCurrentBranch`).
- Unused `World.swift` / `currentWorld`.
- LSP lifecycle and registry issues (M2+ scope).
- Document close/quit races (later milestone).
- Git hooks and user configuration executing code (Git behavior).
