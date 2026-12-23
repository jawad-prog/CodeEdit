# 08 — Risk Register

Ordered by severity, then by likelihood of user impact. Every entry records the required fields.
No issue below was fixed.

Legend: **Confirmed** = source evidence direct. **Strongly suspected** = source evidence plus a
runtime behavior that still needs macOS. **Unverified** = plausible, insufficient evidence.

---

## RSK-01 · Git shell command injection

**Subsystem:** Git / process execution
**Severity:** High
**Confidence:** Confirmed surface; exploit strongly suspected
**Evidence:** `SourceControl/Client/GitClient.swift` (`run`, `generateCommand`), `Utils/ShellClient/Models/ShellClient.swift` (`generateProcessAndPipe`), `Utils/Extensions/String/String+Escaped.swift`, `GitClient+Branches.swift` (`getCurrentBranch`, `deleteBranch`, `renameBranch`), `GitClient+Commit.swift` (`commit`, `add`, `reset`), `GitClient+Remote.swift`, `GitClient+Pull.swift`, `GitClient+Push.swift`, `GitClient+Stash.swift`, `GitClient+CommitHistory.swift`, `GitClient+Clone.swift`, `GitConfigClient.swift`.
**Current behavior:** Commands are strings executed by `/bin/zsh -lic`. Branch names, commit/stash messages, remote names/URLs, file paths and workspace paths are interpolated with no quoting or double-quote-only escaping.
**Expected behavior:** Internal Git operations must never pass untrusted values through a shell. Use `Process` with `/usr/bin/git` and an argument array, or a Git library.
**Validation:** Disposable repository in `/tmp`; canary branch/file/commit message; observe a canary file. Procedure in `10-MACOS-VALIDATION-RUNBOOK.md`.
**Security impact:** Arbitrary command execution with the user's privileges when opening or operating on a crafted repository, or when entering shell metacharacters in a commit message.
**Correctness impact:** String-based error detection can misreport success/failure.
**User impact:** Potential code execution and confusing Git errors.
**Dependencies:** None for the Git client fix; document lifecycle changes separate.
**Suggested remediation:** Replace shell execution with `Process` + argument arrays; separate stdout/stderr; check `terminationStatus`; add cancellation and timeout. If a shell is unavoidable, single-quote with `'\''` escaping and validate refs.
**Acceptance criteria:** No shell is involved in internal Git commands; adversarial branch/file/remote/message tests produce no canary; errors come from exit status; cancellation terminates the child.
**Environment:** macOS + packaged app for the canary; unit tests can run on macOS without GUI.

---

## RSK-02 · Language-server install commands are shell-interpolated

**Subsystem:** LSP registry / package installation
**Severity:** High
**Confidence:** Confirmed surface; exploit strongly suspected
**Evidence:** `LSP/Registry/PackageManagers/Install/PackageManagerProgressModel.swift` (`executeInDirectory(in:_:)`, `runCommand`), `NPMPackageManager.swift` (`runNpmInstall`), `GithubPackageManager.swift` (`gitClone`, source-build commands), `RegistryItem.swift` (`installMethod`).
**Current behavior:** Registry-provided package names, versions, extra packages and source-build commands are joined into shell strings executed by zsh.
**Expected behavior:** Package metadata is untrusted input; installers should build argument arrays and run them without a shell.
**Validation:** Unit tests with fixture registry items containing shell metacharacters; macOS install in a disposable directory.
**Security impact:** Code execution if the registry or its metadata is compromised.
**Correctness impact:** Package names with spaces/special characters fail or behave unexpectedly.
**User impact:** Installation failures; supply-chain exposure.
**Dependencies:** RSK-03 (registry integrity).
**Suggested remediation:** Argument-array `Process` execution; verify registry checksum; constrain metadata characters.
**Acceptance criteria:** No shell for package-manager invocations; checksum mismatch aborts; adversarial fixture produces no canary.
**Environment:** macOS + network + package managers for end-to-end.

---

## RSK-03 · Registry checksums are downloaded but never verified

**Subsystem:** LSP registry
**Severity:** Medium
**Confidence:** Confirmed
**Evidence:** `RegistryManager.swift` (`registryURL`, `checksumURL`), `RegistryManager+HandleRegistryFile.swift` (downloads both, unzips, writes `checksums.txt`, never compares).
**Current behavior:** The registry ZIP is trusted from HTTPS alone; the checksum file is stored but unused.
**Expected behavior:** Compute the ZIP checksum and compare it with the signed/published checksum before unzipping.
**Validation:** Replace the downloaded ZIP with a tampered fixture in a unit test; expect rejection.
**Security impact:** Supply-chain tampering is not detected by the app.
**Correctness impact:** Corrupt downloads can be unzipped and cached.
**User impact:** Potential malicious package metadata or failed installs.
**Dependencies:** RSK-02.
**Suggested remediation:** Verify before unzip; fail closed; delete partial files.
**Acceptance criteria:** A checksum mismatch leaves no registry files and reports an error.
**Environment:** macOS executable unit test; no GUI needed.

---

## RSK-04 · Asynchronous `canClose` result read through a dangling pointer

**Subsystem:** Document lifecycle
**Severity:** High
**Confidence:** Confirmed code pattern; runtime consequence strongly suspected
**Evidence:** `Documents/WorkspaceDocument/WorkspaceDocument.swift` (`shouldCloseWindowController`, lines 241-258), `Editor/Models/Editor/Editor.swift` (`canCloseTab`, lines 282-302).
**Current behavior:** An `UnsafeMutablePointer<Bool>` is allocated, passed to `NSDocument.canClose`, read immediately, and deallocated by `defer`. If the save panel completes later, the callback writes to freed memory.
**Expected behavior:** Wait for the asynchronous delegate callback before deciding to close, and never expose a pointer beyond its lifetime.
**Validation:** macOS GUI: edit a file, trigger tab/window close, leave the save panel open, then choose Save/Cancel; run with Address Sanitizer.
**Security impact:** Memory corruption (use-after-free) can be exploitable.
**Correctness impact:** Wrong close decision; possible crash.
**User impact:** Crash or unexpected close during save prompts.
**Dependencies:** None.
**Suggested remediation:** Replace the pointer with an async state machine/continuation; centralize save/discard/cancel.
**Acceptance criteria:** No `UnsafeMutablePointer` in close paths; Cancel always aborts; Save completes before close; ASan clean.
**Environment:** macOS + Xcode + GUI.

---

## RSK-05 · Cancelling Quit may never reply to the terminate request

**Subsystem:** Application lifecycle
**Severity:** High
**Confidence:** Code path confirmed; AppKit consequence strongly suspected
**Evidence:** `AppDelegate.applicationShouldTerminate` (returns `.terminateLater`), `AppDelegate.documentController(_:didCloseAll:contextInfo:)` (only acts when `didCloseAll` is true).
**Current behavior:** If the user cancels a save panel during Quit, no `reply(toApplicationShouldTerminate:)` is sent.
**Expected behavior:** Reply `false` on cancel and `true` only after cleanup succeeds.
**Validation:** macOS GUI: dirty document → ⌘Q → Cancel; observe whether the app returns to normal or stays terminating.
**Security impact:** None.
**Correctness impact:** App can hang in a terminating state.
**User impact:** App appears frozen or quits unexpectedly.
**Dependencies:** RSK-04.
**Suggested remediation:** Track the termination request; reply on every path; add a timeout.
**Acceptance criteria:** Cancel returns to normal; Save/Discard quits; no unreplied `.terminateLater`.
**Environment:** macOS + GUI.

---

## RSK-06 · File-open completion handler is skipped when absorbed into a workspace

**Subsystem:** Document routing
**Severity:** High
**Confidence:** Confirmed
**Evidence:** `Documents/Controllers/CodeEditDocumentController.swift` (`openDocument(withContentsOf:display:completionHandler:)`, lines 78-100; `openFileInExistingWorkspace`, lines 105-122).
**Current behavior:** On a successful workspace tab open, the method returns without calling `completionHandler`.
**Expected behavior:** Always invoke the completion handler with the resulting document or nil.
**Validation:** Unit test with a temp workspace and an open file; assert the callback fires. GUI: open `codeedit://` URL with a line number inside a workspace.
**Security impact:** None.
**Correctness impact:** Cursor position and error handling are skipped; callers can hang.
**User impact:** Opening a file at a line may not move the cursor; drop-to-open UI may not dismiss.
**Dependencies:** None.
**Suggested remediation:** Call the handler on every branch; return the existing `CodeFileDocument`.
**Acceptance criteria:** Callback fires exactly once for workspace and standalone opens.
**Environment:** macOS executable unit test; GUI for the URL scheme.

---

## RSK-07 · Workspace find/replace can overwrite unsaved editor buffers

**Subsystem:** Search / document integrity
**Severity:** High
**Confidence:** Strongly suspected
**Evidence:** `Documents/WorkspaceDocument/WorkspaceDocument+FindAndReplace.swift` (`replaceOccurrencesInFile`, `replaceRange`), `CodeFileDocument.presentedItemDidChange` (refuses reload while edited).
**Current behavior:** Replace reads and writes files on disk without checking open/edited documents.
**Expected behavior:** Route replacements through open `CodeFileDocument`s or refuse when a dirty buffer exists.
**Validation:** macOS GUI: open and edit a file without saving, run workspace replace, inspect buffer and disk, then save.
**Security impact:** None.
**Correctness impact:** Lost updates and stale editor content.
**User impact:** Data loss.
**Dependencies:** None.
**Suggested remediation:** Coordinate through NSFileCoordinator/NSDocument; update or block dirty buffers.
**Acceptance criteria:** No unsaved content can be silently overwritten; open buffers reflect replacements.
**Environment:** macOS + GUI; an in-process integration test can cover the document part.

---

## RSK-08 · External reload sends `didOpen` without `didClose`

**Subsystem:** LSP document sync
**Severity:** Medium
**Confidence:** Confirmed code; server impact strongly suspected
**Evidence:** `CodeFileDocument.read(from data:)` posts `didOpenNotification`; `presentedItemDidChange` calls it on external change; `LSPService.openDocument` sends `textDocument/didOpen`; `LanguageServerFileMap.addDocument` resets version to 0.
**Current behavior:** A URI can receive multiple `didOpen` notifications.
**Expected behavior:** `didClose` then `didOpen`, or a single open plus `didChange`.
**Validation:** Real language server, external edit, inspect LSP trace.
**Security impact:** None.
**Correctness impact:** Server-side document state corruption; stale diagnostics/tokens.
**User impact:** Wrong highlighting or diagnostics after external edits.
**Dependencies:** None.
**Suggested remediation:** Separate initial-open notification from reload; send close or change appropriately.
**Acceptance criteria:** Exactly one `didOpen` per URI per server session; external reload produces `didChange` or close/open.
**Environment:** macOS + language server.

---

## RSK-09 · Installed language servers are not connected to the runtime

**Subsystem:** LSP registry / LSPService
**Severity:** High
**Confidence:** Confirmed
**Evidence:** `RegistryManager.swift` (records `installedLanguageServers`), `LanguageServerSettings.swift` (`InstalledLanguageServer` has no path), `LSPService.swift` (reads only `developerSettings.lspBinaries`), `PackageManagerProtocol.getBinaryPath` (never called).
**Current behavior:** Installing a server does not make it start.
**Expected behavior:** An installed, enabled server is resolved and used for matching documents.
**Validation:** macOS: install a server, open a matching file, observe no child process; after manual binary entry, observe a process.
**Security impact:** None directly.
**Correctness impact:** Core LSP feature appears broken.
**User impact:** Code intelligence unavailable after install.
**Dependencies:** RSK-02, RSK-03.
**Suggested remediation:** Resolve and store executable paths per installed package; connect to `LSPService`; honor the enable toggle.
**Acceptance criteria:** Install → open matching document → server starts; disable → no start; restart not required.
**Environment:** macOS + external package managers.

---

## RSK-10 · LSP client start and shutdown races

**Subsystem:** LSP lifecycle
**Severity:** Medium
**Confidence:** Confirmed code; runtime impact strongly suspected
**Evidence:** `LSPService.openDocument` (await between lookup and insert), `LSPService.closeWorkspace` (spawns `Task`, no timeout, does not cancel `eventListeningTasks`), `LanguageServer.shutdown`.
**Current behavior:** Duplicate servers can start; close can overlap with opens/edits; event listeners can outlive clients.
**Expected behavior:** One client per key, serialized lifecycle, deterministic cleanup.
**Validation:** macOS stress test: open several files quickly; close workspace while editing; count processes and inspect logs.
**Security impact:** Orphaned processes.
**Correctness impact:** Wrong client used; leaked processes; crashes during shutdown.
**User impact:** Resource leaks and flaky LSP.
**Dependencies:** RSK-09.
**Suggested remediation:** In-flight task map; actor/serialized state machine; cancellation and timeout; cancel event tasks on close.
**Acceptance criteria:** Exactly one process per key; no process after workspace close; no task leaks.
**Environment:** macOS + language server.

---

## RSK-11 · Most LSP capabilities have no product UI

**Subsystem:** LSP usability
**Severity:** Medium
**Confidence:** Confirmed
**Evidence:** `Features/LSP/LanguageServer/Capabilities/*`; `CodeFileView.swift` passes no completion or jump-to-definition delegate; only semantic token provider is consumed.
**Current behavior:** Completion, hover, definition, references, rename, formatting, symbols, signature help, inlay hints and others are request wrappers only.
**Expected behavior:** Each capability has a trigger, UI, and request/response consumer.
**Validation:** Search for consumers; GUI test each command.
**Security impact:** None.
**Correctness impact:** No effect on implemented features.
**User impact:** LSP feels limited to coloring.
**Dependencies:** RSK-09, RSK-10, RSK-12.
**Suggested remediation:** Deliver capabilities incrementally with delegates and UI.
**Acceptance criteria:** Each shipped capability has a command, a request, a display, and a test.
**Environment:** macOS + GUI + language server.

---

## RSK-12 · Server-originated requests and diagnostics are stubbed

**Subsystem:** LSP protocol handling
**Severity:** Medium
**Confidence:** Confirmed
**Evidence:** `LSPService+Events.swift` (`handleRequest` TODO; `handleNotification` only `windowLogMessage`; publish-diagnostics case commented out).
**Current behavior:** Server requests are dropped; push diagnostics are dropped.
**Expected behavior:** Respond to configuration/folders/apply-edit/refresh requests and deliver diagnostics.
**Validation:** Server that sends `workspace/configuration` or push diagnostics; observe trace and UI.
**Security impact:** None.
**Correctness impact:** Servers may fail or degrade; no diagnostics UI.
**User impact:** Missing errors/warnings and unreliable servers.
**Dependencies:** RSK-09.
**Suggested remediation:** Implement request/notification dispatch, diagnostics model, and UI.
**Acceptance criteria:** Server requests receive valid responses; diagnostics appear in the editor.
**Environment:** macOS + language server.

---

## RSK-13 · Terminals and tasks can outlive workspace closure

**Subsystem:** Terminal / tasks
**Severity:** Medium
**Confidence:** Strongly suspected
**Evidence:** `TerminalCache` (global, per-ID removal only), `WorkspaceDocument.close` (does not call `TaskManager.stopAllTasks` or clear the cache), `UtilityAreaViewModel.removeTerminals`.
**Current behavior:** Closing a workspace nils the models but the global cache may retain terminal views and their shells; running tasks may continue.
**Expected behavior:** Closing a workspace stops its tasks and terminates its terminals.
**Validation:** macOS: start `sleep 600` in a terminal and a task, close workspace, check `ps`.
**Security impact:** Orphaned processes.
**Correctness impact:** Resource leaks; background commands keep running.
**User impact:** Battery/CPU use, unexpected processes.
**Dependencies:** None.
**Suggested remediation:** Workspace-owned terminal registry; explicit shutdown in `WorkspaceDocument.close`.
**Acceptance criteria:** No child shell/task remains after workspace close.
**Environment:** macOS + GUI.

---

## RSK-14 · Multiple Sparkle updater instances

**Subsystem:** Update / macOS integration
**Severity:** Medium
**Confidence:** Strongly suspected
**Evidence:** `CodeEditApp.swift`, `AppDelegate.swift`, `SettingsWindow.swift` each create `SoftwareUpdater()`; each wraps `SPUStandardUpdaterController(startingUpdater: true)`.
**Current behavior:** Up to three updater controllers start.
**Expected behavior:** One updater instance shared through the app.
**Validation:** macOS: launch, inspect Sparkle logs/behavior, trigger update checks from menu and settings.
**Security impact:** Update integrity is handled by Sparkle/signatures, but conflicting instances can misbehave.
**Correctness impact:** Duplicate checks, warnings, or broken update UI.
**User impact:** Update failures.
**Dependencies:** None.
**Suggested remediation:** One `SoftwareUpdater` in the app composition root, injected into scenes.
**Acceptance criteria:** One updater; both menu and settings drive it.
**Environment:** macOS + signed app + appcast.

---

## RSK-15 · `openWindow` used outside SwiftUI view context

**Subsystem:** macOS lifecycle
**Severity:** Medium
**Confidence:** Strongly suspected
**Evidence:** `AppDelegate.swift` (`@Environment(\.openWindow)`), `CodeEditDocumentController.swift` (same), `LSPService.swift` (unreachable code; documented caveat).
**Current behavior:** Environment value may be the default no-op in non-view types.
**Expected behavior:** Use a scene-opening mechanism valid outside views, or move the action into a view/command.
**Validation:** macOS GUI: close last workspace with "show welcome" preference; choose Welcome reopen behavior.
**Security impact:** None.
**Correctness impact:** Welcome window may not open.
**User impact:** Confusing app state after closing the last window.
**Dependencies:** None.
**Suggested remediation:** Centralize scene opening in a SwiftUI command or injected closure.
**Acceptance criteria:** Welcome opens reliably from delegate/document-controller paths.
**Environment:** macOS + GUI.

---

## RSK-16 · LaunchServices election database write is sandbox/path fragile

**Subsystem:** Extensions / macOS integration
**Severity:** Medium
**Confidence:** Strongly suspected
**Evidence:** `ExtensionDiscovery.swift` (`dbURL`, `activateDisabledExtensions`, `activateUnapprovedExtensions`), sandbox entitlements.
**Current behavior:** App attempts to read/write a system LaunchServices SQLite database to auto-enable/approve extensions.
**Expected behavior:** Rely on system extension-approval UI or a supported API.
**Validation:** Packaged, signed app: install a disabled extension, launch, inspect Console/logs and System Settings.
**Security impact:** Writes to a system database; may be blocked or could alter extension approvals if permitted.
**Correctness impact:** Auto-activation silently fails (errors printed).
**User impact:** Extensions do not appear enabled.
**Dependencies:** RSK-17.
**Suggested remediation:** Remove auto-approval; direct users to the supported approval flow. If retained, detect and report failure.
**Acceptance criteria:** No unsupported system DB writes; extension enablement works through supported UI.
**Environment:** macOS + signed app + extension.

---

## RSK-17 · App-group entitlement validity and Finder handoff

**Subsystem:** App groups / Finder extension
**Severity:** Medium
**Confidence:** Unverified
**Evidence:** `CodeEdit.entitlements`, `OpenWithCodeEdit.entitlements` (bare `$(TeamIdentifierPrefix)`), `FinderSync.swift`, `AppDelegate.checkForFilesToOpen`.
**Current behavior:** Both targets declare the same groups; handoff uses `UserDefaults(suiteName:)`.
**Expected behavior:** A single valid group identifier shared by both targets.
**Validation:** Signed app + extension: right-click in Finder, "Open in CodeEdit", observe file opening; inspect `codesign -d --entitlements`.
**Security impact:** A malformed group could fail or share defaults unexpectedly.
**Correctness impact:** Finder handoff or defaults sharing may fail.
**User impact:** Finder integration does not work.
**Dependencies:** Signing identity.
**Suggested remediation:** Use one conventional group id (for example `group.app.codeedit.shared`) in both targets and provision it.
**Acceptance criteria:** Extension writes and app reads the same suite; Finder open works.
**Environment:** macOS + signing + packaged application.

---

## RSK-18 · Extension entitlements are declared but not enforced

**Subsystem:** Extensions
**Severity:** Medium
**Confidence:** Confirmed no enforcement; runtime trust boundary unknown
**Evidence:** `CodeEditKit/Entitlements.swift` (`Entitlement`), `CodeEditKit/CodeEditExtension.swift` (`var entitlements`), no app references to extension entitlements.
**Current behavior:** Extensions can declare `.workspace`/`.currentfile`, but the app does not check them.
**Expected behavior:** The host enforces what an extension can access.
**Validation:** Build a test extension requesting nothing and observe what it can access through XPC/environment.
**Security impact:** An extension may access more than it declares.
**Correctness impact:** None directly.
**User impact:** Weaker extension trust model.
**Dependencies:** RSK-16.
**Suggested remediation:** Define the extension data surface and enforce entitlements in the XPC interface.
**Acceptance criteria:** An extension without an entitlement cannot receive that data.
**Environment:** macOS + extension fixture.

---

## RSK-19 · No security-scoped bookmark persistence

**Subsystem:** File access / sandbox
**Severity:** Medium
**Confidence:** Confirmed absence; runtime impact strongly suspected
**Evidence:** `CodeEdit.entitlements` has `com.apple.security.files.bookmarks.app-scope`; no bookmark code found.
**Current behavior:** The app relies on AppKit document restoration and user selection for access.
**Expected behavior:** Persist security-scoped bookmarks for reopened workspaces if needed.
**Validation:** Sandboxed app: open a folder outside the container, relaunch, see whether files are accessible.
**Security impact:** Bookmark mishandling can over-grant access; absence is safer but breaks usability.
**Correctness impact:** Reopened workspace may not read files.
**User impact:** "Open recent" fails after relaunch.
**Dependencies:** App sandbox.
**Suggested remediation:** Create/start/stop bookmarks for user-selected roots; store them securely.
**Acceptance criteria:** Reopened workspace reads files without re-prompting, and releases access on close.
**Environment:** macOS + signed sandboxed app.

---

## RSK-20 · File-presenter reload may deadlock on the main thread

**Subsystem:** CodeFileDocument / external changes
**Severity:** High
**Confidence:** Unverified
**Evidence:** `CodeFileDocument.presentedItemDidChange` calls `DispatchQueue.main.sync`.
**Current behavior:** Synchronous main-queue dispatch from the file-presenter callback.
**Expected behavior:** Hop asynchronously or assert not main.
**Validation:** macOS: external edit while file open, with hang detection; sample the process if it hangs.
**Security impact:** None.
**Correctness impact:** Deadlock freezes the app.
**User impact:** App hang on external file change.
**Dependencies:** AppKit delivery behavior.
**Suggested remediation:** Use `await MainActor.run`-equivalent or detect main thread and run inline.
**Acceptance criteria:** External change reloads without deadlock from any queue.
**Environment:** macOS + GUI + external editor.

---

## RSK-21 · Hardened runtime exceptions weaken protections

**Subsystem:** Security / build
**Severity:** Medium
**Confidence:** Confirmed
**Evidence:** `project.pbxproj` `RUNTIME_EXCEPTION_ALLOW_JIT = YES`, `RUNTIME_EXCEPTION_DISABLE_LIBRARY_VALIDATION = YES`.
**Current behavior:** JIT and unsigned/invalid library loading are allowed.
**Expected behavior:** The minimum exceptions required, documented and reviewed.
**Validation:** Build with exceptions removed; run LSP/terminal/editor tests; inspect failures.
**Security impact:** Reduces hardened-runtime mitigation against injected libraries.
**Correctness impact:** Some language servers may fail without JIT.
**User impact:** Mostly invisible unless exploited.
**Dependencies:** Language servers, SwiftTerm.
**Suggested remediation:** Narrow exceptions, document why, consider per-process exceptions for child servers.
**Acceptance criteria:** App and dependencies run with documented minimal exceptions.
**Environment:** macOS + signing/notarization.

---

## RSK-22 · Keychain key is provider-independent

**Subsystem:** Accounts / credentials
**Severity:** Medium
**Confidence:** Confirmed
**Evidence:** `AccountsSettingsSigninView.swift` line 228 (`github_\(username)_enterprise` for all providers).
**Current behavior:** Tokens for different providers/usernames can collide.
**Expected behavior:** Key includes provider and server identity.
**Validation:** Unit test with a Keychain test prefix: store GitHub and GitLab tokens for the same username; assert distinct retrieval.
**Security impact:** Wrong token used, credential disclosure across providers.
**Correctness impact:** Authentication failures.
**User impact:** Account sign-in confusion.
**Dependencies:** RSK-23.
**Suggested remediation:** Structured key (`provider.host.username`) and migration.
**Acceptance criteria:** Distinct accounts never share a keychain item.
**Environment:** macOS executable test (Keychain) or GUI.

---

## RSK-23 · SwiftTerm is pinned to a branch

**Subsystem:** Dependencies
**Severity:** Low
**Confidence:** Confirmed
**Evidence:** `Package.resolved` (`thecoolwinter/SwiftTerm`, branch `codeedit`, revision `2f36f54`).
**Current behavior:** Resolution follows a mutable branch pin.
**Expected behavior:** A tag/revision in a reproducible manifest.
**Validation:** Re-resolve packages and compare revisions.
**Security impact:** Supply-chain drift.
**Correctness impact:** Non-reproducible builds.
**User impact:** Unexpected terminal regressions after resolution.
**Dependencies:** SwiftTerm fork maintenance.
**Suggested remediation:** Tag the fork and pin by version.
**Acceptance criteria:** `Package.resolved` pins an immutable version/tag.
**Environment:** Xcode/SwiftPM.

---

## RSK-24 · Large-file performance is unmeasured

**Subsystem:** Editor engine
**Severity:** Informational
**Confidence:** Unverified
**Evidence:** Performance-aware design in CodeEditTextView/SourceEditor; no benchmarks in the repo.
**Current behavior:** Unknown latency/memory on large files.
**Expected behavior:** Defined targets and measured behavior.
**Validation:** macOS + Instruments with 1/10/100 MB fixtures.
**Security impact:** None.
**Correctness impact:** Unknown.
**User impact:** Possible hangs.
**Dependencies:** None.
**Suggested remediation:** Add benchmarks and profile.
**Acceptance criteria:** Documented targets and measured results.
**Environment:** macOS + Xcode + Instruments.

---

## Register summary

| Severity | IDs |
|---|---|
| High | RSK-01, 02, 04, 05, 06, 07, 09, 20 |
| Medium | RSK-03, 08, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22 |
| Low | RSK-23 |
| Informational | RSK-24 |

The count does not imply that all issues are equally likely. See each confidence field.
