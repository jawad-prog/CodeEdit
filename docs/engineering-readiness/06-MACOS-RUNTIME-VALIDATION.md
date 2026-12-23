# 06 — macOS Runtime Validation

Status: static evidence reviewed. No runtime validation was possible on this Linux host.

## Platform constraint classification

| Class | Meaning | Examples here |
|---|---|---|
| Linux executable | Can be checked on this host | Git state, source greps, static file inventory, JSON/plist parsing |
| macOS executable | Needs macOS to run | `xcodebuild test`, app unit tests, SwiftTerm PTY behavior |
| Requires Xcode | Needs the toolchain/SDK to build | Any build, archive, test bundle |
| Requires GUI interaction | Needs a user/automation to click | Save panels, quit cancellation, settings, extension approval |
| Requires packaged application | Needs a signed `.app` with embedded extension | App groups, Finder Sync, sandbox container paths, LaunchServices |
| Requires signing or notarization | Needs an identity | Entitlement validation, Sparkle update signature, distribution |
| Requires specific external services | Needs network/accounts | GitHub/GitLab/Bitbucket APIs, Mason registry, package managers |

No build or test result is fabricated. There is no Swift toolchain and no Xcode on this host:
`command -v swift` and `command -v xcodebuild` both return nothing.

## Sandbox path nuance

Several app paths are written as `~/Library/Application Support/CodeEdit/...`. In a sandboxed app,
`FileManager.homeDirectoryForCurrentUser` resolves inside the app container
(`~/Library/Containers/app.codeedit.CodeEdit/Data`), so the physical path differs from the
logical one. This is INFERRED from App Sandbox semantics, not observed here. It matters for:
- LaunchServices database path;
- app-group handoff;
- where settings/themes/databases actually live;
- any external tool that tries to read those files.

## Runtime validation matrix

Legend for "Needs runtime": what a real macOS environment must establish.

### RT-01: LaunchServices extension-election database write

- Static evidence: `ExtensionDiscovery.dbURL` =
  `URL.libraryDirectory/Preferences/com.apple.LaunchServices/com.apple.LaunchServices.SettingsStore.sql`;
  GRDB writes `Election` rows; errors are caught and printed.
- Established statically: the code targets a system-owned database; the app has no entitlement for
  that path; under sandbox `URL.libraryDirectory` may resolve to the container, where the file
  does not exist.
- Needs runtime: whether the path resolves correctly, whether the sandbox permits read/write,
  whether the extension is enabled/approved as a result.
- Prerequisite: packaged, signed app with the extension installed.
- Class: macOS executable + packaged application + GUI interaction.

### RT-02: `openWindow` outside a view context

- Static evidence: `@Environment(\.openWindow)` in `AppDelegate` (NSApplicationDelegate),
  `CodeEditDocumentController` (NSDocumentController), and unreachable `LSPService` code.
- Established statically: these types are not SwiftUI `View`s; environment values are installed by
  the view hierarchy. `LSPService` even documents that the value reads default outside a view.
- Needs runtime: whether "Welcome" opens after the last workspace closes, and whether reopen
  behavior `.welcome` works from the delegate.
- Prerequisite: app build, GUI.
- Class: macOS executable + GUI interaction.

### RT-03: Multiple Sparkle updater instances

- Static evidence: `SoftwareUpdater()` in `CodeEditApp.swift`, `AppDelegate.swift` and
  `SettingsWindow.swift`.
- Established statically: three `SPUStandardUpdaterController(startingUpdater: true)` wrappers can
  exist.
- Needs runtime: whether Sparkle warns, crashes, refuses to start, or silently uses one instance.
- Prerequisite: signed app with a valid feed.
- Class: macOS executable + packaged application.

### RT-04: Terminal cache and shell cleanup

- Static evidence: `TerminalCache.shared` is a global UUID→view map; only per-ID removals exist;
  `WorkspaceDocument.close` does not clear it or kill shells.
- Established statically: no wholesale cleanup path exists.
- Needs runtime: whether closing a workspace deallocates the views (and thus the shells), or
  whether shells survive. Check with `ps` before/after.
- Prerequisite: app build, terminal open, GUI.
- Class: macOS executable + GUI interaction.

### RT-05: App-group entitlement validity

- Static evidence: both entitlements include `app.codeedit.CodeEdit.shared` and
  `$(TeamIdentifierPrefix)`.
- Established statically: the first looks like a normal group identifier; the second is a bare team
  prefix, not a conventional group name.
- Needs runtime: whether the shared suite resolves and Finder handoff works.
- Prerequisite: signed app + extension with a team identity.
- Class: packaged application + signing.

### RT-06: Finder handoff

- Static evidence: FinderSync writes `openInCEFiles` to the shared suite and opens the app;
  `AppDelegate` polls and removes it.
- Established statically: the data path is complete in code.
- Needs runtime: Finder menu appears, extension enabled, defaults shared, file opens, no double
  open.
- Prerequisite: packaged app with Finder extension enabled in System Settings.
- Class: packaged application + GUI interaction.

### RT-07: Extension entitlement enforcement

- Static evidence: `CodeEditKit.Entitlement` defines `.workspace` and `.currentfile`; no app code
  reads or enforces them.
- Established statically: no enforcement exists in this repository.
- Needs runtime: whether ExtensionKit/XPC sandboxing limits extension access independently.
- Prerequisite: third-party extension build.
- Class: packaged application + external extension.

### RT-08: Security-scoped file access

- Static evidence: bookmark entitlement present, no bookmark code; documents rely on AppKit
  restoration and user-selected URLs.
- Established statically: no app-managed bookmarks.
- Needs runtime: whether restored workspaces can still read files after relaunch, especially outside the container.
- Prerequisite: signed sandboxed app, folder outside the container, relaunch.
- Class: packaged application + GUI interaction.

### RT-09: Large-file performance

- Static evidence: visible-range layout, async tree-sitter thresholds (1 MB content, 1 KB edit,
  match limit 256), chunked LSP, non-published text storage.
- Established statically: the design is performance-aware.
- Needs runtime: latency, memory, hangs for 1 MB, 10 MB, 100 MB files; Instruments profiles.
- Prerequisite: macOS + Instruments + test fixtures.
- Class: macOS executable + Xcode.

### RT-10: `canClose` pointer race and quit cancellation

- Static evidence: pointer read immediately after `canClose`; `didCloseAll == false` does not reply.
- Established statically: the code assumes synchronous completion and has no false branch reply.
- Needs runtime: save panel held open; Cancel; Save; observe crash/hang/close decision.
- Prerequisite: GUI app with a dirty document.
- Class: macOS executable + GUI interaction.

### RT-11: `presentedItemDidChange` main-thread deadlock

- Static evidence: `DispatchQueue.main.sync` inside the file-presenter callback.
- Established statically: a deadlock occurs if the callback is already on the main queue.
- Needs runtime: external edit while file open, with a watchdog/hang report.
- Prerequisite: GUI app, external editor.
- Class: macOS executable + GUI interaction.

### RT-12: Workspace replace vs unsaved buffer

- Static evidence: direct disk write; no check for open/edited documents.
- Established statically: no guard exists.
- Needs runtime: dirty buffer, workspace replace, then save/autosave; compare content.
- Prerequisite: GUI app.
- Class: macOS executable + GUI interaction.

### RT-13: LSP duplicate client and shutdown races

- Static evidence: no in-flight guard; `closeWorkspace` spawns a task; event tasks not canceled.
- Established statically: the race windows exist.
- Needs runtime: open two files quickly, count server processes; close workspace during edits, check processes/logs.
- Prerequisite: configured language server, macOS, packaged or dev build.
- Class: macOS executable + external service (server binary).

### RT-14: Git command injection canary

- Static evidence: string interpolation into `/bin/zsh -lic`.
- Established statically: controllable values reach the shell.
- Needs runtime: canary file under `/tmp` in a disposable repository; no destructive command.
- Prerequisite: macOS app + disposable repo.
- Class: macOS executable + GUI interaction.

### RT-15: Registry installation and LSP start

- Static evidence: installed metadata has no path; `LSPService` reads only developer settings.
- Established statically: no automatic start path.
- Needs runtime: install a real server with a package manager and confirm no process appears.
- Prerequisite: macOS, network, npm/cargo/etc.
- Class: macOS executable + external services.

### RT-16: Notifications and system integration

- Static evidence: `NotificationManager` posts in-app and system notifications when inactive.
- Needs runtime: notification authorization, delivery, dismissal.
- Prerequisite: packaged app.
- Class: packaged application + GUI.

### RT-17: Hardened runtime exceptions

- Static evidence: JIT allowed, library validation disabled.
- Established statically: the exceptions are configured.
- Needs runtime: whether language servers or other embedded code require them; whether removing them breaks startup.
- Prerequisite: signed build with and without exceptions.
- Class: signing/notarization + external services.

## Summary

| Issues fully establishable statically | Issues requiring macOS runtime |
|---|---|
| Code paths, interpolation surfaces, missing guards, entitlement contents, dependency versions, test inventory | Actual crashes, hangs, deadlocks, sandbox denials, process leaks, performance, updater conflicts, extension approval |

The static evidence is strong enough to prioritize fixes. It is not strong enough to declare the
runtime outcomes confirmed.
