# 05 — Remaining Native Validation

GitHub-hosted macOS CI (once authorized and run) validates compilation and automated tests.
It does not prove signed, interactive native behavior. Status of each item below is currently
**Not tested** or **Blocked**, because no macOS run has occurred.

| Item | Status | Why | Required environment |
|---|---|---|---|
| Sandboxed Git execution | Blocked | Requires a signed, sandboxed app; hosted CI uses ad-hoc signing and has no provisioning profile | Signed macOS app with entitlements |
| HTTPS credential helpers | Not tested | Requires a private remote or credential helper; no production credentials allowed | macOS + test remote + helper |
| SSH authentication | Not tested | Requires an SSH agent/key and a reachable remote | macOS + disposable SSH remote |
| Xcode Command Line Tools discovery | Not tested | Depends on the user's `/usr/bin/git` shim and CLT installation | macOS with and without CLT |
| GUI clone progress | Not tested | Requires network clone and visual inspection | macOS GUI + network |
| Source-control UI behavior | Not tested | Requires GUI interaction with branches, staging, commit, push/pull | macOS GUI |
| Signed application behavior | Blocked | No signing identity/provisioning in this environment | Developer ID or development certificate |
| Interactive cancellation | Not tested | Requires killing a long Git operation through the UI and observing the child process | macOS GUI + process inspection |
| Security-scoped file access | Not tested | Requires a sandboxed app, a folder outside the container, and relaunch | Signed sandboxed app |
| App-group / Finder extension | Blocked | Requires signing and the Finder extension enabled | Signed app + extension |
| Keychain access groups | Blocked | Requires signing/team identity | Signed app |
| Git hooks / user config | Not tested | A repository can execute configured hooks/helpers; this is Git behavior, not CodeEdit shell injection | Disposable repo with a benign hook |
| Large-output / pipe stress | Not tested | Automated test covers 100 files only | macOS CI or local run |
| Concurrency stress | Not tested | Three concurrent read-only commands only | macOS CI |
| Process leak after cancellation | Not tested | Needs a long-running Git process and `ps` observation | macOS GUI/CLI |

## Status definitions

- **Passed**: observed successful on a real macOS environment.
- **Failed**: observed failing.
- **Blocked**: cannot be attempted without missing signing/credentials/hardware.
- **Not tested**: possible but not yet run.
- **Requires interactive macOS validation**: needs a human or GUI automation on macOS.

## Important distinction

An ad-hoc-signed hosted CI run can prove:
- the code compiles;
- unit/integration tests pass;
- basic Git process execution works in the runner's environment.

It cannot prove:
- sandbox access decisions that depend on a real signed app and provisioning;
- Keychain/app-group behavior;
- Finder extension behavior;
- GUI or credential-helper interaction.

No claim of signed or sandboxed behavior is made from hosted CI alone.

## Suggested manual sequence after CI

1. Signed build on a Mac.
2. Open a disposable repository; verify branch list, status, stage, commit.
3. Clone a local and a private HTTPS repository; inspect progress and auth.
4. Repeat with SSH.
5. Cancel a long fetch; check the process tree.
6. Open a workspace outside the container, relaunch, verify file access.
7. Enable the Finder extension; open a file from Finder.
8. Check Console for sandbox or LaunchServices denials.
