# 09 — Implementation Roadmap

Dependency-aware, grouped into the requested seven areas. This is a plan only. Nothing was
implemented. Estimates are relative ("small", "medium", "large"), not calendar dates.

## Sequencing overview

```mermaid
flowchart LR
    M1[M1 Git process hardening] --> M2[M2 Registry integrity]
    M3[M3 Close/quit state machine] --> M4[M4 Document integrity]
    M1 --> M4
    M2 --> M5[M5 Server catalog/runtime]
    M3 --> M5
    M5 --> M6[M6 LSP lifecycle]
    M6 --> M7[M7 LSP UI capabilities]
    M6 --> M8[M8 Diagnostics/server requests]
    M3 --> M9[M9 Terminal/task ownership]
    M9 --> M10[M10 macOS integration]
    M5 --> M10
    M10 --> M11[M11 Performance]
    M4 --> M12[M12 Maintainability]
    M8 --> M12
```

Recommended order: M1, M3, M2, M4, M5, M6, M7/M8, M9, M10, M11, M12.

---

# Group 1: Security and process execution

## M1 · Git process execution hardening

**Objective:** Remove shell interpretation from internal Git operations and make errors/cancellation deterministic.
**Scope:** `GitClient` and all extensions, `GitConfigClient`, `ShellClient` usage for Git. Not terminals/tasks.
**Prerequisites:** macOS build; disposable repository fixture.
**Dependencies:** None.
**Expected source files:** `SourceControl/Client/GitClient*.swift`, `GitConfigClient.swift`, possibly a new Git process abstraction; `Utils/ShellClient` remains for terminal/task use.
**Tests required:** Argument construction for every operation; adversarial branch/file/remote/message tests; exit-status mapping; cancellation; existing status parser.
**Acceptance criteria:** No shell for Git; canary tests produce no file; stderr/stdout separate; nonzero exit surfaces an error; cancellation kills the child.
**Risks:** Ref names with unusual characters; worktree paths; credential prompts; behavior differences in Git versions.
**Rollback:** Keep the old shell-backed implementation behind a compile-time flag until the new path passes tests; no data migration.

## M2 · Registry integrity and installer execution

**Objective:** Verify registry downloads and run installers without shell interpolation.
**Scope:** `RegistryManager+HandleRegistryFile`, `PackageManagerProgressModel`, NPM/Cargo/Pip/Go/GitHub managers, checksum handling.
**Prerequisites:** M1 process helper; network fixtures; package-manager availability on macOS.
**Dependencies:** None (parallel to M1), benefits from M1.
**Expected source files:** `LSP/Registry/RegistryManager*.swift`, `PackageManagers/Install/*`, `PackageManagers/Sources/*`, `PackageSourceParser/*`.
**Tests required:** Checksum mismatch rejection; metadata with shell metacharacters; argument-array assertions; cancel kills child.
**Acceptance criteria:** Tampered ZIP rejected; no shell for install commands; cancel leaves no child process.
**Risks:** Package managers expect shell features; some installers genuinely need a shell; download formats vary.
**Rollback:** Feature flag for the new installer path; registry cache can be deleted and re-downloaded.

---

# Group 2: Document lifecycle and data integrity

## M3 · Close/quit state machine

**Objective:** Replace pointer-based asynchronous close decisions with a correct, awaitable state machine.
**Scope:** `WorkspaceDocument.shouldCloseWindowController`, `Editor.canCloseTab`, `AppDelegate.applicationShouldTerminate`, `documentController(_:didCloseAll:)`.
**Prerequisites:** macOS GUI; save-panel automation or manual test script.
**Dependencies:** None (highest priority).
**Expected source files:** `Documents/WorkspaceDocument/WorkspaceDocument.swift`, `Editor/Models/Editor/Editor.swift`, `AppDelegate.swift`, `Documents/Controllers/CodeEditWindowController*.swift`.
**Tests required:** Unit tests for the decision state machine; GUI tests for Save/Discard/Cancel on tab close, window close and Quit; ASan run.
**Acceptance criteria:** Cancel always aborts; Save completes before close; Quit always replies; no pointer escapes; ASan clean.
**Risks:** AppKit sheet ordering; multiple edited documents; termination timeout.
**Rollback:** The new state machine can be limited to tab close first, then window/quit.

## M4 · Document integrity and external-change coordination

**Objective:** Prevent workspace replace from overwriting unsaved buffers; fix duplicate `didOpen`; coordinate external reload.
**Scope:** `WorkspaceDocument+FindAndReplace`, `CodeFileDocument.read/presentedItemDidChange`, `LSPService.openDocument`, `EditorStateRestoration` cleanup.
**Prerequisites:** M3; language server for the LSP part.
**Dependencies:** M3.
**Expected source files:** `WorkspaceDocument+FindAndReplace.swift`, `CodeFileDocument.swift`, `LSPService.swift`, `LanguageServer+DocumentSync.swift`, `EditorLayout+StateRestoration.swift`.
**Tests required:** Dirty-buffer replacement; external reload didOpen/didClose; main-thread file presenter; restoration with a missing file; DB row cleanup.
**Acceptance criteria:** No unsaved content lost; one didOpen per URI; no main-thread deadlock; restoration survives one missing file.
**Risks:** NSFileCoordinator/NSDocument interactions; editor package state.
**Rollback:** Guard workspace replace behind a dirty-buffer check first (small, safe), then the rest.

---

# Group 3: LSP correctness and usability

## M5 · Language-server catalog and runtime wiring

**Objective:** Make installed, enabled servers available to `LSPService` without manual path entry.
**Scope:** Registry metadata, settings model, `LSPService` binary resolution, enable/disable, refresh.
**Prerequisites:** M2 (trustworthy install), macOS + package managers.
**Dependencies:** M2, M3.
**Expected source files:** `LanguageServerSettings.swift`, `RegistryManager*.swift`, `LSPService.swift`, `LanguageServer.swift`, Developer/Servers settings views.
**Tests required:** Path resolution per manager; settings round-trip; enable/disable; manual override precedence; integration with a fixture server.
**Acceptance criteria:** Install → open matching file → server starts; disable stops it; manual override wins; changes apply without a full restart or the UI says restart.
**Risks:** Binary layouts differ per package manager; sandbox path access; server arguments.
**Rollback:** Keep manual `lspBinaries` as the fallback and gate auto-resolution behind a setting.

## M6 · LSP lifecycle, concurrency and cancellation

**Objective:** One client per key, deterministic shutdown, no leaked tasks or processes.
**Scope:** `LSPService` start/stop/close, event listeners, request cancellation, timeouts.
**Prerequisites:** M5; fixture server.
**Dependencies:** M5.
**Expected source files:** `LSPService.swift`, `LSPService+Events.swift`, `LanguageServer*.swift`, `LanguageServerFileMap.swift`.
**Tests required:** Duplicate-start stress; workspace close during edits; shutdown timeout; event-task cancellation; document deallocation cleanup.
**Acceptance criteria:** Exactly one process per key; no process/task after close; timeouts bounded; no stale file-map entries.
**Risks:** LanguageClient internals; server-specific shutdown behavior.
**Rollback:** Add the in-flight guard first (small), then serialize shutdown.

## M7 · LSP UI capabilities (completion, hover, definition first)

**Objective:** Turn protocol wrappers into user features.
**Scope:** Completion delegate + popup, hover popover, definition navigation. Later: references, rename, formatting, symbols.
**Prerequisites:** M6; language server; GUI.
**Dependencies:** M6.
**Expected source files:** `CodeFileView.swift`, `EditorAreaView.swift`, new LSP UI providers/models, `LanguageServer+Completion/Hover/Definition.swift`, `LSPUtil.swift`.
**Tests:** Unit tests for item-to-edit mapping; integration with a scripted server; UI tests for popup/navigation.
**Acceptance criteria:** Each capability has a trigger, request, rendering, cancellation and test. No capability is claimed without UI.
**Risks:** CodeEditSourceEditor delegate API; popup focus; range mapping.
**Rollback:** Each capability is an independent commit/flag.

## M8 · Diagnostics and server-originated requests

**Objective:** Deliver push/pull diagnostics and respond to server requests.
**Scope:** `LSPService+Events`, diagnostics models, editor decorations, workspace configuration responses.
**Prerequisites:** M6.
**Dependencies:** M6.
**Expected source files:** `LSPService+Events.swift`, `LanguageServer+Diagnostics.swift`, editor decoration integration, `LanguageServer.swift` init capabilities.
**Tests:** Scripted server requests; diagnostic publish/clear; UI display.
**Acceptance criteria:** Servers receive valid responses; diagnostics show and clear; no unhandled request warnings in the trace.
**Risks:** Server-specific request variants; UI performance with many diagnostics.
**Rollback:** Handle requests defensively and log unknown ones; diagnostics UI can be feature-flagged.

---

# Group 4: Terminal and task reliability

## M9 · Terminal and task ownership

**Objective:** Tie terminals and tasks to a workspace and clean them up deterministically.
**Scope:** `TerminalCache`, `UtilityAreaViewModel`, `WorkspaceDocument.close`, `TaskManager`, `CEActiveTask` signals.
**Prerequisites:** macOS + PTY.
**Dependencies:** M3.
**Expected source files:** `TerminalCache.swift`, `UtilityAreaViewModel.swift`, `WorkspaceDocument.swift`, `TaskManager.swift`, `CEActiveTask.swift`, `CEActiveTaskTerminalView.swift`.
**Tests required:** Spawn shell/task, close workspace, assert pid gone; signal delivery to process group; re-run task.
**Acceptance criteria:** No child process after workspace close; SIGINT/SIGTERM reach the intended process tree; tests that were disabled can be explained or fixed.
**Risks:** Process-group semantics; user may want a task to continue after closing a window.
**Rollback:** Introduce a workspace-owned registry without changing user-visible behavior, then switch cleanup on.

---

# Group 5: macOS integration

## M10 · Sandbox, app groups, Finder, scenes and updater

**Objective:** Resolve runtime integration questions and remove unsupported behaviors.
**Scope:** App-group identifiers, LaunchServices DB writes, `openWindow` call sites, Sparkle singleton, security-scoped access, extension entitlements.
**Prerequisites:** Signing identity, packaged app, extension, GUI.
**Dependencies:** M5, M9.
**Expected source files:** Entitlements, `ExtensionDiscovery.swift`, `AppDelegate.swift`, `CodeEditDocumentController.swift`, `SoftwareUpdater.swift`, `CodeEditApp.swift`, `SettingsWindow.swift`, workspace document access code.
**Tests required:** Packaged-app manual matrix (`10-MACOS-VALIDATION-RUNBOOK.md`); Finder handoff; relaunch access; updater check; extension approval.
**Acceptance criteria:** Finder open works; no unsupported system DB writes; one updater; welcome opens reliably; restored workspace has access.
**Risks:** Provisioning/app-group setup; system extension approval; signing.
**Rollback:** Each integration is independent; app-group changes require coordinated signing.

---

# Group 6: Performance

## M11 · Large-file and workspace performance baseline

**Objective:** Measure before optimizing.
**Scope:** Editor open/typing/scroll, highlighting, LSP batching, workspace indexing, memory.
**Prerequisites:** macOS + Instruments + fixtures.
**Dependencies:** M10 (stable runtime).
**Expected source files:** No production change initially; `CodeEditTextView`/`CodeEditSourceEditor` if optimization needed.
**Tests required:** Benchmark harness with 1/10/100 MB files; time-to-open, keystroke latency, memory, scroll FPS.
**Acceptance criteria:** Recorded baseline and targets; regressions detectable.
**Risks:** External package changes; machine variance.
**Rollback:** Measurement-only milestone has no product rollback.

---

# Group 7: Maintainability and cleanup

## M12 · Documentation, test infrastructure and low-risk cleanup

**Objective:** Remove stale docs and add the missing safety net.
**Scope:** DocC references, comments, test plan, test fixtures, lint, dependency pin, Keychain key, autosave timer, undo retention.
**Prerequisites:** M1-M10 outcomes.
**Dependencies:** M4, M8.
**Expected source files:** `Documentation.docc/*`, test files (in a future authorized milestone), `Package.resolved`, `AccountsSettingsSigninView.swift`, `CodeFileDocument.swift`, `UndoManagerRegistration.swift`.
**Tests required:** The new tests from earlier milestones; a documentation link check.
**Acceptance criteria:** No stale DocC symbol references; snapshot/registry tests either run or are documented as intentionally skipped; dependencies pinned reproducibly; Keychain keys are distinct.
**Risks:** Low.
**Rollback:** Each cleanup is independent.

---

## What to do first

1. **M1** (Git execution) and **M3** (close/quit) are the highest-value, lowest-ambiguity fixes.
2. **M2** and **M4** close the remaining security and data-loss surfaces.
3. **M5** and **M6** are prerequisites for any honest LSP feature claim.
4. **M7/M8** deliver LSP value.
5. **M9/M10** address process and macOS integration reliability.
6. **M11** measures performance before optimizing.
7. **M12** last.

## Architectural redesign vs targeted fixes

- **Targeted fixes:** M1, M3, M4 (dirty-buffer guard), M6 (in-flight guard), M12.
- **Small architectural changes:** M2 (process abstraction), M5 (server catalog), M9 (workspace-owned terminal registry).
- **Feature work:** M7, M8.
- **Investigation/measurement:** M10 runtime matrix, M11 performance.

Do not combine the Git process rewrite with LSP feature work in one change set.
