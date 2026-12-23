# 07 — Test Coverage Gaps

Status: test inventory read from source. No test was executed (no macOS/Xcode on this host).
This document proposes tests; it does not add or modify any test file.

## Test suite at a glance

| Target | Files | Frameworks | Notes |
|---|---|---|---|
| `CodeEditTests` | 47 | XCTest + Swift Testing | Includes mocks and helpers |
| `CodeEditUITests` | 11 | XCUITest | Requires a built app and GUI |
| Snapshot suites | `CodeEditUIUnitTests`, `WelcomeModuleUnitTests` | SnapshotTesting | Skipped by the test plan/scheme |
| Registry tests | `RegistryTests` | Swift Testing | Skipped by the test plan |

No coverage threshold, fuzzing, performance benchmark or concurrency stress test is configured.

## Per-subsystem readiness

### 1. LSP synchronization and lifecycle

Existing:
- `LanguageServer+CodeFileDocument`: open/close, full and incremental didChange.
- `LanguageServer+DocumentObjects`: objects installed on open, cleared on close.
- `SemanticTokenMapTests`, `SemanticTokenStorageTests`.

Missing:
- `LSPService` start/reuse/stop, duplicate-start race, workspace close, shutdown timeout.
- Binary resolution from registry or developer settings.
- Cancellation and request timeout.
- Server-originated requests and diagnostics.
- Error surfacing.
- Duplicate didOpen after external reload.

Quality limitations:
- Mock `BufferingServerConnection`, not a real server.
- No process lifecycle assertions.
- No concurrency stress.

Suitable:
- Unit: client-key isolation, in-flight deduplication, version tracking, didOpen/didClose sequencing, binary resolution.
- Integration: mock `InitializingServer` with a scripted server; fault injection for shutdown.
- UI: semantic highlighting visible; completion/hover once implemented.
- macOS-required: real server process, kill/restart, sandbox.

### 2. Shell argument handling and Git command construction

Existing:
- `GitClientTests.statusParseNullAtEnd` only.

Missing:
- Argument quoting/escaping, especially single quotes and `$()`.
- Branch names, commit messages, remotes, paths, workspace paths.
- Exit status, stderr separation, cancellation, timeout.

Quality limitations:
- The only test parses a fixed string; it never executes Git.
- No property-based or adversarial inputs.

Suitable:
- Unit: command builder should take an argument array; test each operation's arguments.
- Integration: disposable repository with canary payloads (see runbook).
- UI: stage/discard/commit a file with a quote in its name.
- macOS-required: real zsh/Git execution and process status.

### 3. Git operations and source-control state

Existing:
- Status parser only.

Missing:
- Stage/unstage/commit/discard, branch create/rename/delete/checkout, remote add/remove, pull/push/fetch/stash, ahead/behind, error handling.

Quality limitations:
- No repository fixture; no mock shell.
- `SourceControlManager` state refresh untested.

Suitable:
- Unit: parser edge cases (renames, unmerged, UTF-8 paths, NULs).
- Integration: temporary repo with a scripted Git sequence.
- UI: Git sheet flows and navigator states.
- macOS-required: real Git and shell.

### 4. Document lifecycle

Existing:
- `CodeFileDocumentTests`: UTF-8 read/write and edit notifications.
- `UndoManagerRegistrationTests`.
- `EditorStateRestorationTests`.
- `LanguageServer+CodeFileDocument` (LSP side).

Missing:
- Save/discard/cancel panels, `canClose` asynchronous behavior.
- Quit cancellation and terminate reply.
- Workspace replace with a dirty buffer.
- Autosave after close.
- Workspace close with open tabs/tasks/terminals.
- External reload and duplicate didOpen.
- Concurrent close/save.

Quality limitations:
- `CodeFileDocumentTests` uses small in-memory cases.
- No AppKit run-loop-driven tests.
- No UI test for the quit/save flow.

Suitable:
- Unit: change-count state, encoding, autosave scheduling, pointer-free close decision helper.
- Integration: `NSDocumentController` with temp documents; save-panel automation is hard, so extract decision logic.
- UI: quit with dirty doc → Cancel/Save/Discard.
- macOS-required: NSDocument panels and AppKit behavior.

### 5. Workspace restoration

Existing:
- `EditorStateRestorationTests` (cursor/scroll SQLite).

Missing:
- `EditorLayout` encode/decode, selected tab, missing files, split tree, workspace state keys, window frame, utility area.
- Migration from older state shapes.

Quality limitations:
- Persistence tests cover only the SQLite side, not the `UserDefaults` layout.
- No round-trip test through `EditorRestorationState`.

Suitable:
- Unit: encode/decode a multi-split layout; missing-file handling; corrupt data.
- Integration: close/reopen a workspace in-process with a temp folder.
- UI: relaunch restores tabs/splits.
- macOS-required: window restoration and AppKit state.

### 6. Terminal cleanup and shell lifecycle

Existing:
- `ShellIntegrationTests` (bash/zsh, login).
- `UtilityAreaViewModelTests` (add/remove/replace terminals).
- `CEActiveTaskTests` (run, exit, clear) and `TaskManagerTests` (some signal tests disabled).

Quality limitations:
- Tests start real shells; dependent on the user's shell files and machine.
- Disabled signal tests indicate known unreliability.
- No test that a terminal process is actually dead after removal/workspace close.

Suitable:
- Unit: terminal model selection, cache key behavior.
- Integration: spawn a shell, remove it, assert pid gone; close workspace and assert.
- UI: terminal tab switching keeps state.
- macOS-required: PTY, process signals, sandbox.

### 7. Persistence

Existing:
- `CEWorkspaceSettingsTests` checks only path names.
- `EditorStateRestorationTests`.
- `RecentsStoreTests` (external package behavior).

Missing:
- `Settings` JSON round-trip and defaults/migration.
- Workspace settings save/delete-when-empty.
- Keychain read/write/delete and key collision.
- UserDefaults workspace state.
- Theme loading.
- App-group defaults.

Quality limitations:
- No test isolates the real user settings directory; tests could touch user state if they use singletons.
- `Settings.shared` is global.

Suitable:
- Unit: encode/decode with missing/new keys; keychain with a test service/prefix.
- Integration: temp workspace settings file.
- UI: settings change persists across relaunch.
- macOS-required: Keychain and sandbox container.

### 8. Finder handoff

Existing: none.

Missing: extension writes defaults; main app reads/removes; multi-file; invalid path; app not running.

Suitable:
- Unit: path joining/splitting.
- Integration: shared suite round-trip (may need entitlements).
- UI: Finder menu.
- macOS-required + packaged application: Finder Sync activation, app group.

### 9. Editor model, tabs and splits

Existing:
- `DocumentsUnitTests` split-view snapping/haptics.
- Fuzzy search tests.

Missing:
- Tab open/close/history/temporary tab invariants.
- Split tree flatten/find/gather.
- Editor selection when tabs close.
- File document sharing across tabs.

Quality limitations:
- Split tests focus on geometry, not editor state.

Suitable:
- Unit: `Editor` state machine, `EditorLayout` operations, restoration.
- Integration: open/close many tabs, split, close active.
- UI: tab drag, close, history.
- macOS-required: focus and rendering.

### 10. Settings propagation

Existing: none.

Missing: `@AppSettings` read/write, environment injection, theme selection, per-document overrides, precedence.

Suitable:
- Unit: key-path binding and defaults.
- Integration: SwiftUI view observation (hard), or model-level publisher.
- UI: toggle a setting and verify editor/terminal update.
- macOS-required: UI.

### 11. Extensions

Existing: none (Registry tests are for LSP install, and skipped).

Missing: discovery, XPC handshake, environment publishing, extension tabs, activation/approval, entitlements.

Quality limitations: no extension fixture.

Suitable:
- Unit: `ExtensionInfo` model mapping, tab id generation.
- Integration: mock XPC service.
- UI: enable an extension and see its sidebar.
- macOS-required + packaged: ExtensionKit.

### 12. Search and indexing

Existing:
- MemoryIndexing, MemorySearch, AsyncIndexing, WorkspaceDocument Index, Find, FindAndReplace tests.

Quality limitations:
- Regex replace test is empty (`testSearchWithOptionRegularExpression`, `testFindAndReplaceWithOptionRegularExpression`).
- Tests use the in-memory index, not a persisted index.
- No tests for replacing while files are open/dirty.

Suitable:
- Unit: regex + case-insensitive combination (the TD-5 bug), special characters, large files.
- Integration: workspace replace with open documents.
- UI: find navigator results and replace.
- macOS-required: Search Kit behavior and file coordination.

### 13. Tasks

Existing:
- `CEActiveTaskTests`, `TaskManagerTests`.

Quality limitations:
- Signal tests disabled.
- Real shells.
- No workspace-close cleanup test.

Suitable:
- Unit: exit-code mapping, status transitions.
- Integration: run a short command, terminate, verify child pid.
- UI: task menu, start/stop, output.
- macOS-required: PTY and signals.

### 14. Source-control UI

Existing: none beyond models.

Missing: changed-file list, stage/unstage, commit field, branch picker, sheet states, alerts.

Suitable:
- Unit: view-model state.
- Integration: manager + temp repo.
- UI: navigator flows.
- macOS-required: GUI.

### 15. Security

Existing: none.

Missing: shell injection canaries, entitlement checks, keychain access groups, registry integrity, bookmark access.

Suitable:
- Unit: command builders reject/quote metacharacters.
- Integration: disposable repo canaries.
- macOS-required: sandbox, code signing, app groups.

### 16. Performance

Existing: none.

Missing: large-file editing, indexing, LSP batching, workspace open, memory.

Suitable:
- Unit/integration benchmarks with `XCTMetric` or Instruments.
- macOS-required: real text rendering and timing.

## Highest-value test additions (proposed, not implemented)

1. Git command argument construction with adversarial inputs.
2. `LSPService` lifecycle with a mock server.
3. Quit/save/cancel state machine extracted from AppKit callbacks.
4. Workspace replace with dirty documents.
5. Workspace layout restoration round-trip.
6. Terminal process cleanup after workspace close.
7. Settings JSON migration round-trip.
8. Finder handoff defaults round-trip.
