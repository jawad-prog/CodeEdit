# 01 — Validated Findings

Status of prior findings from `docs/system-understanding/` after re-checking against HEAD
`fa2aebd8`. No source changed since those documents were produced.

Legend:
- **Confirmed** — source or Git evidence directly matches.
- **Confirmed with nuance** — true, with an important qualification.
- **Still inferred** — supported, but runtime behavior cannot be shown statically.
- **Unverified** — no evidence beyond possibility.
- **Not a defect** — reclassified as expected behavior or incomplete feature.

## Repository findings

| Prior claim | Re-check | Result |
|---|---|---|
| HEAD `fa2aebd8`, branch `main`, clean tree except docs | `git status`, `git rev-parse HEAD` | Confirmed |
| Fork equals upstream `main` | Upstream `ls-remote` in prior stage returned same SHA; no new upstream check was needed because HEAD is unchanged | Confirmed for this HEAD |
| 874 tracked files, 2,186 commits | `git ls-files`, `git rev-list` | Confirmed |
| No tags in this clone | `git tag` | Confirmed |
| Docs correspond to source | Docs are untracked additions; HEAD unchanged | Confirmed |

## LSP findings

| Prior claim | Re-check | Result |
|---|---|---|
| Document open/close/change sync implemented | `LanguageServer+DocumentSync.swift`; tests `LanguageServer+CodeFileDocument.swift` | Confirmed |
| Semantic token highlighting is the only LSP feature wired into the editor UI | `grep` for capability methods outside `Capabilities/` returns only `SemanticTokenHighlightProvider` (plus a doc comment) | Confirmed |
| Completion/hover/definition/references/rename/formatting/diagnostics have protocol methods but no UI | All capability files inspected by function list; no consumers | Confirmed |
| Server-originated requests and most notifications are stubbed | `LSPService+Events.swift` has TODO cases and only handles `windowLogMessage` | Confirmed |
| Registry-installed servers are not started by `LSPService` | `LSPService` builds binaries only from `developerSettings.lspBinaries`; `InstalledLanguageServer` stores no path | Confirmed |
| Push diagnostics are not presented | `textDocumentPublishDiagnostics` case is commented out in event handler | Confirmed |
| Shutdown has a 2-second timeout then SIGKILL | `AppDelegate.terminateLanguageServers`, `withTimeout`, `killAllServers` | Confirmed |
| LSP close can race with workspace close | `closeWorkspace` spawns a `Task`; called from `removeDocument` | Confirmed code, runtime impact inferred |
| Duplicate server starts are possible | `openDocument` awaits `startServer` with no in-flight guard | Strongly suspected |

## Git and process findings

| Prior claim | Re-check | Result |
|---|---|---|
| Git runs through `/bin/zsh -lic`, not a Git library | `GitClient.generateCommand`, `ShellClient.generateProcessAndPipe` | Confirmed |
| `cd "..."` escaping only escapes quotes | `String+Escaped.swift` | Confirmed with nuance: inside double quotes, `$`, backticks and `\` still expand |
| Branch names, remotes, commit messages, paths are interpolated into shell strings | `GitClient+Branches/Commit/Remote/Pull/Push/Stash/CommitHistory`, `GitConfigClient` | Confirmed |
| Exit status is not checked in `ShellClient.run` | No `waitUntilExit` or `terminationStatus` in `run` | Confirmed |
| Combined stdout/stderr | Both set to same `Pipe` | Confirmed |
| Live clone stream has termination handling | `runAsync` checks `terminationStatus` at end | Confirmed |
| No cancellation-to-process path | No `onTermination` in `runAsync`; sync `run` blocks | Confirmed |
| Shell environment is not predictable | login interactive shell sources user rc files | Confirmed by construction; exact effects user-dependent |
| Injection is exploitable | Surface confirmed, no payload executed | Not yet verified end-to-end |

## Document lifecycle findings

| Prior claim | Re-check | Result |
|---|---|---|
| Open-file routing skips the completion handler | `CodeEditDocumentController.openDocument` returns after `openFileInExistingWorkspace` | Confirmed |
| `canClose` result is read synchronously from a pointer | `WorkspaceDocument.shouldCloseWindowController`; `Editor.canCloseTab` | Confirmed code pattern; runtime consequence still inferred |
| Cancelling quit does not reply to the terminate request | `AppDelegate.documentController(_:didCloseAll:)` only acts when `didCloseAll == true` | Confirmed code; AppKit hang behavior strongly suspected |
| Autosave timer is not invalidated on document close | `CodeFileDocument.close()` does not touch `autosaveTimer` | Confirmed |
| External reload sends another `didOpen` without `didClose` | `read(from data:)` posts `didOpenNotification`; `LSPService.openDocument` sends `textDocument/didOpen` | Confirmed code; server impact strongly suspected |
| Workspace replace can overwrite unsaved editor content | `replaceOccurrencesInFile` writes the file directly; open documents do not get a save guard | Strongly suspected |
| `presentedItemDidChange` can deadlock on main thread | It calls `DispatchQueue.main.sync` | Unverified: depends on delivery queue |

## Finder/extension findings

| Prior claim | Re-check | Result |
|---|---|---|
| Finder Sync writes `openInCEFiles` to app-group defaults and opens the app | `FinderSync.swift` | Confirmed |
| Main app polls every second and removes the key | `AppDelegate.checkForFilesToOpen` | Confirmed |
| Extension entitlements are declared but not enforced | `CodeEditKit` only defines `Entitlement`; no app enforcement references | Confirmed no enforcement; runtime trust boundary unknown |
| LaunchServices DB path is system-owned | `ExtensionDiscovery.dbURL` points at `~/Library/Preferences/com.apple.LaunchServices/...` | Confirmed with nuance: under sandbox, `URL.libraryDirectory` may resolve to the container, making the path wrong; runtime required |

## macOS runtime findings

| Prior claim | Re-check | Result |
|---|---|---|
| Three `SoftwareUpdater` instances exist | `CodeEditApp.swift`, `AppDelegate.swift`, `SettingsWindow.swift` each construct one | Confirmed |
| `TerminalCache` is global and never cleared wholesale | Only per-ID removals found | Confirmed |
| `openWindow` is used outside view context | `AppDelegate`, `CodeEditDocumentController`; also unreachable `LSPService` code | Confirmed code; runtime effect strongly suspected |
| App-group entitlement includes a bare team prefix | Entitlements files | Confirmed; validity unverified |
| No security-scoped bookmark code | `grep` found none | Confirmed |
| Hardened runtime has JIT and library-validation exceptions | Build settings | Confirmed |

## Corrections and downgrades

1. **Persistence paths need a sandbox qualifier.** Documents use logical paths such as
   `~/Library/Application Support/CodeEdit/...`. In a sandboxed app, `FileManager.homeDirectoryForCurrentUser`
   resolves inside the app container. The logical path is correct for code, but the physical path
   at runtime is container-relative. This is a documentation nuance, not a code defect.
2. **`CodeEditUI` is not a framework.** Already corrected in the system docs: the app has no
   separate CodeEditUI target.
3. **LSP capability methods are not product features.** Confirmed and emphasized: protocol
   implementation only.
4. **The task-brief file count differs.** The checkout has 874 tracked files, not 1,182+.
   The checkout is authoritative.

No prior finding was fully overturned.
