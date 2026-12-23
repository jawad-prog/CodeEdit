# 10 — macOS Validation Runbook

Status: procedure only. **None of this was executed.** The current host is Linux with no Swift
or Xcode. Run this on a dedicated macOS test machine after explicit authorization.

## Safety rules

- Do not run these procedures against this repository or a real user workspace.
- Use disposable directories under `/tmp` for canaries and fixtures.
- Never run a payload that deletes, overwrites or exfiltrates data. Canaries only create a file.
- Do not change project settings or source during validation.
- Collect evidence and then stop; do not fix anything in the same session.
- There is no destructive Git command in this runbook (`reset --hard`, `clean -fd`, force push,
  rebase, branch -D are intentionally absent).

## 1. Environment

```bash
sw_vers
xcode-select -p
xcodebuild -version
swift --version
xcrun --sdk macosx --show-sdk-version
uname -m
```

Required:
- macOS 14 or newer.
- Xcode with the macOS SDK (the project was last upgraded with Xcode 26-era tooling).
- Optional for release checks: a signing identity and provisioning profiles.
- Optional for LSP checks: a language server binary (for example `sourcekit-lsp`,
  `pylsp`, `typescript-language-server`) and its runtime.

Record versions in the evidence file.

## 2. Build

```bash
cd /path/to/CodeEdit
xcodebuild \
  -project CodeEdit.xcodeproj \
  -scheme CodeEdit \
  -configuration Debug \
  -destination 'platform=macOS' \
  -skipPackagePluginValidation \
  build
```

If package resolution is needed:

```bash
xcodebuild -resolvePackageDependencies -project CodeEdit.xcodeproj -scheme CodeEdit
```

Open in Xcode for GUI testing:

```bash
open CodeEdit.xcodeproj
```

## 3. Unit and integration tests

```bash
xcodebuild \
  -project CodeEdit.xcodeproj \
  -scheme CodeEdit \
  -destination 'platform=macOS' \
  -skipPackagePluginValidation \
  -testPlan CodeEditTestPlan \
  test
```

Notes:
- UI tests need an interactive GUI session and accessibility permission for the test runner.
- Snapshot suites and `RegistryTests` are currently skipped by the plan.
- Record the result bundle path and attach failures verbatim.

## 4. Evidence collection

Console logs:

```bash
log stream --level debug --predicate 'process == "CodeEdit"'
```

Process tree:

```bash
ps -axo pid,ppid,pgid,etime,command | grep -i codeedit
```

Sample a hang:

```bash
sample CodeEdit 5 -file /tmp/codeedit-hang.txt
```

Entitlements and signing (read-only):

```bash
codesign -d --entitlements :- /Applications/CodeEdit.app
codesign -dv --verbose=4 /Applications/CodeEdit.app
spctl -a -vv /Applications/CodeEdit.app
```

Installed extensions (read-only):

```bash
pluginkit -m -A -D -v
```

LaunchServices DB (read-only; adjust path):

```bash
sqlite3 "$HOME/Library/Preferences/com.apple.LaunchServices/com.apple.LaunchServices.SettingsStore.sql" \
  "select identifier, userElection from Election limit 20;"
```

Do not write to this database manually.

## 5. Address Sanitizer

In Xcode: Scheme → Run → Diagnostics → Address Sanitizer (and Thread Sanitizer for the LSP race
checks). Use a Debug build. Reproduce the document close/save path.

```bash
xcodebuild ... -enableAddressSanitizer YES test
```

## 6. Check procedures

Each check: precondition → steps → expected → evidence → classification.

### RT-02: `openWindow` outside views

1. Settings → General → Reopen Behavior = Welcome.
2. Close every workspace window.
3. Expected: Welcome window appears.
4. Also set "After the last window is closed" = Show Welcome and close the last window.
5. Record: window appears / does not / crash.
6. Save log lines mentioning `openWindow` or scene activation.

### RT-03: Sparkle updater instances

1. Launch the app with a valid appcast or the existing feed.
2. Open Console, filter `Sparkle` and `CodeEdit`.
3. Trigger "Check for Updates" from the menu, then from Settings.
4. Record any duplicate-instance warnings, crashes, or inconsistent check dates.
5. `defaults read app.codeedit.CodeEdit | grep -i sparkle` (read-only) if needed.

### RT-04: Terminal and task cleanup

1. Open a terminal; run `sleep 600 &` or `sleep 600` in the foreground.
2. Note the shell and sleep PIDs with `ps`.
3. Start a long-running task.
4. Close the workspace window (and the document if needed).
5. Check `ps -p <pids>`.
6. Expected: no orphaned shell/task. Record actual.

### RT-05 / RT-06 / RT-17: App group, Finder handoff, extension

1. Install a signed build with the Finder extension.
2. System Settings → General → Login Items & Extensions → Finder extensions → enable.
3. Right-click a file in Finder → "Open in CodeEdit".
4. Expected: the app opens the file.
5. `codesign -d --entitlements :-` both the app and `.appex`; compare group identifiers.
6. If it fails: record the defaults suite read/write with `defaults read app.codeedit.CodeEdit.shared`.

### RT-01: LaunchServices election write

1. Install an extension that is disabled/unapproved.
2. Launch the app.
3. Watch the Console for errors printed by `ExtensionDiscovery`.
4. Check the extension's approval state in System Settings.
5. Check whether the sandbox container has a LaunchServices path:
   `ls -la "$HOME/Library/Containers/app.codeedit.CodeEdit/Data/Library/Preferences"`.
6. Expected: no crash; extension either appears through supported UI or auto-activation fails visibly. Record which path was used.

### RT-08: Security-scoped access after relaunch

1. Build a signed sandboxed app.
2. Open a folder outside the container.
3. Quit and relaunch.
4. Reopen the recent workspace.
5. Try to open, read and save files.
6. Expected: access works or the app requests access again. Record the failure mode.

### RT-10: Close/quit state machine

Preconditions: Debug + Address Sanitizer, one file edited but unsaved.

1. Close the tab; leave the save panel open for several seconds; choose Cancel.
2. Repeat and choose Save.
3. Quit with ⌘Q; leave the panel open; choose Cancel.
4. Expected: Cancel returns to the app; Save closes; Quit-Cancel leaves the app usable.
5. Record: crash, hang, wrong decision, ASan report.

### RT-11: File-presenter deadlock

1. Open a file in CodeEdit.
2. From another process, append a line to a **copy** in `/tmp` that CodeEdit has open.
3. Watch for a hang; if it hangs, run `sample CodeEdit 5`.
4. Expected: content reloads or a logged refusal; no hang.

### RT-12: Workspace replace vs dirty buffer

1. Create `/tmp/ce-replace/example.swift` with `let value = 1`.
2. Open the workspace `/tmp/ce-replace` in CodeEdit.
3. Edit the buffer to `let value = 2` **without saving**.
4. Run workspace Find & Replace `value` → `3`.
5. Inspect the editor buffer and the file on disk.
6. Then save the editor buffer.
7. Expected: no silent loss of the `2` edit. Record actual.

### RT-13: LSP process lifecycle

1. Configure a working server in Developer Settings `lspBinaries`.
2. Open two files of that language quickly.
3. `pgrep -fl <server-name>` → expected one process per (language, workspace).
4. Edit while closing the workspace.
5. After close, `pgrep -fl <server-name>` → expected none.
6. Record duplicate processes, logs, and crashes.

### RT-14: Git injection canary

Use a disposable repository. Validate the branch name first.

```bash
rm -rf /tmp/ce-git-canary
mkdir -p /tmp/ce-git-canary
cd /tmp/ce-git-canary
git init
git config user.email "test@example.com"
git config user.name "Test"
git commit --allow-empty -m "init"

# Canary branch. Validate before creating; do not proceed if invalid.
branch='x$(touch${IFS}/tmp/codeedit-git-canary)'
git check-ref-format --branch "$branch" && git checkout -b "$branch" || echo "branch invalid, skip"
```

Then:
1. Open `/tmp/ce-git-canary` in CodeEdit.
2. Trigger source-control refresh (open the Source Control navigator).
3. Check `ls -l /tmp/codeedit-git-canary`.
4. Expected for a fixed build: no canary. Expected for the current build if vulnerable: canary appears.

Commit-message canary (user-entered, safe):

```
$(touch /tmp/codeedit-commit-canary)
```

File-name canary (relative, stays inside the disposable repo):

```bash
cd /tmp/ce-git-canary
git checkout -
touch "x'; touch codeedit-file-canary; '"
git status
```

Stage that file through the CodeEdit UI; check for `codeedit-file-canary` in the repo root.

Cleanup:

```bash
rm -rf /tmp/ce-git-canary /tmp/codeedit-git-canary /tmp/codeedit-commit-canary
```

Record the exact branch/file/message and whether the canary appeared.

### RT-15: Registry install → server start

1. Install a small LSP from Settings → Language Servers.
2. Open a matching file in a workspace.
3. `pgrep -fl <server>`.
4. Expected after a fix: process starts. Expected now: no process.
5. Manually add the binary in Developer Settings, restart, repeat. Record the difference.

### RT-09: Large-file performance

```bash
mkdir -p /tmp/ce-large
python3 - <<'PY'
with open('/tmp/ce-large/large.swift','w') as f:
    for i in range(200000):
        f.write(f"let value{i} = {i}\n")
PY
```

1. Open the file in CodeEdit with Instruments → Time Profiler / Allocations attached.
2. Measure time to open, time to first keystroke, typing latency, scroll smoothness, memory.
3. Repeat at 1 MB, 10 MB, 100 MB.
4. Record machine, OS, build, results.

### RT-07: Extension entitlements

There is no extension fixture in this repository. To validate:
1. Build a minimal ExtensionKit extension against `CodeEditKit`.
2. Declare no entitlements.
3. Observe whether it can access workspace or current-file data through the XPC environment.
4. Record the exposed surface.
This requires an external test extension project.

### RT-16: Notifications

1. With the app inactive, trigger a task notification.
2. Check system notification delivery and authorization.
3. With the app active, check the in-app panel.
4. Record authorization state and duplicates.

### RT-18: Hardened runtime exceptions

Only after a signed build is available:
1. Build with the exceptions removed.
2. Run editor, terminal, Git and LSP checks.
3. Record failures.
4. Do not change the checked-in settings as part of validation.

## 7. Classification for the report

For each check record one:

- Verified through runtime execution
- Verified through existing tests
- Verified through source inspection
- Inferred
- Not yet verified

and one environment class:

- Linux executable
- macOS executable
- Requires Xcode
- Requires GUI interaction
- Requires packaged application
- Requires signing/notarization
- Requires external services

## 8. Evidence template

```
Check:
Build / commit:
macOS / Xcode:
Steps:
Expected:
Actual:
Console excerpt:
Process list:
Screenshot / sample:
Classification:
Environment class:
```

## 9. What this runbook cannot settle

- Exact performance targets without an agreed baseline.
- Whether a given language server supports a capability.
- Whether a signing certificate/app group is available in the environment.
- Third-party extension behavior without an extension fixture.
