# CRITICAL WORKFLOWS

The workflows a new owner must be able to trace. Full detail and diagrams are in
`19-cross-module-data-flow.md`; related documents are linked per item.

## 1. Open a workspace

`NSOpenPanel`/Welcome/Finder → `CodeEditDocumentController.openDocument(withContentsOf:)` →
`NSDocumentController` → `WorkspaceDocument.read(from:)` → `initWorkspaceState` →
`CEWorkspaceFileManager` + FSEvents + `SourceControlManager` + `EditorManager` + `TaskManager` +
`CEWorkspaceSettings` → `makeWindowControllers()` → `CodeEditWindowController` →
`CodeEditSplitViewController` → `WorkspaceView`.

Critical invariant: a folder must be routed to `WorkspaceDocument` through `Info.plist`'s
`public.folder` document type. Files are routed to `CodeFileDocument` or absorbed into an open
workspace first.

See `03-application-lifecycle.md`, `07-workspace-and-document-management.md`.

## 2. Open a file

- If the file is under an open workspace: `openFileInExistingWorkspace` finds the nearest
  workspace by shared path components, resolves the `CEWorkspaceFile`, opens a tab. No new
  document.
- Otherwise: `CodeFileDocument` is created, read, given its own window, and announced to
  `LSPService`.

Critical invariant: `CEWorkspaceFile.fileDocument` is the shared document for all tabs of that
file. Closing the last tab clears it.

## 3. Edit text

`TextView` mutates `NSTextStorage` → layout/selection update → `Highlighter` queries tree-sitter
and LSP providers → attributes applied → `CombineCoordinator` marks the document edited →
`LSPContentCoordinator` batches edits every 250 ms → `LanguageServer.documentChanged` →
semantic token provider refreshes highlighting.

Critical invariant: the `NSTextStorage` is owned by `CodeFileDocument`, shared with the editor,
and not `@Published` for performance.

See `06-editor-engine.md`.

## 4. Save a file

`CodeEditWindowController.saveDocument` or the menu → `CodeFileDocument.save` → `NSDocument`
writes `data(ofType:)` using the source encoding. Missing parent directories are recreated first.
Auto-save, when enabled, is scheduled 2 seconds after a change.

## 5. Close a tab or window

- Tab: `Editor.canCloseTab` → `NSDocument.canClose` save/discard/cancel panel → remove tab, clear
  change count, close document, nil file document.
- Window: `CodeEditWindowController.windowShouldClose` tears down panels and child controllers.
- Workspace close: `WorkspaceDocument.close()` saves restoration state, nils models, cleans the
  file manager and settings.
- Last document: `CodeEditDocumentController.removeDocument` shuts down the workspace's LSP
  clients and applies the reopen/quit preference.

## 6. Quit

`AppDelegate.applicationShouldTerminate` → if dirty, `closeAllDocuments`; otherwise interrupt
tasks and shut down language servers. LSP shutdown has a 2-second timeout, then `SIGKILL`.
Always replies to the terminate request.

Critical invariant: every path must eventually call
`NSApplication.shared.reply(toApplicationShouldTerminate: true)`.

## 7. Run a task

Task toolbar → `TaskManager.executeActiveTask` → `CETask` lookup →
`CEActiveTask.run` → `CEActiveTaskTerminalView.startProcess` → SwiftTerm `LocalProcess` →
`/bin/zsh -lic "<command>"` → terminal output view → exit status mapping → activity notification.

Critical invariant: a `Process` can only start once, so re-running renews the process in the same
`CEActiveTaskTerminalView` and waits for the previous run to leave `.running`.

See `09-terminal-and-task-execution.md`.

## 8. Terminal session

Utility area → `TerminalEmulatorView` → `TerminalCache` reuse or `CELocalShellTerminalView` →
SwiftTerm `LocalProcess` PTY → shell with injected integration scripts. Views can leave the
hierarchy without killing the shell.

## 9. Git operation

Source control UI → `SourceControlManager` → `GitClient` → `ShellClient` →
`/bin/zsh -lic` → `git` → parsed output → `SourceControlManager` published state →
`CEWorkspaceFileManager` Git decorations → navigator/outline reload.

Critical invariant: Git is a child process; exit codes are not directly propagated, only parsed
from output.

See `10-git-and-source-control.md`.

## 10. Language server lifecycle

`CodeFileDocument.didOpen` → `LSPService.openDocument` → reuse or `LanguageServer.createServer`
→ `DataChannel.localProcessChannel` → `InitializingServer.initializeIfNeeded` → capabilities →
`textDocument/didOpen` → document objects installed → edits sent → semantic token requests.

Shutdown: workspace removal → `closeWorkspace` → `shutdown`; app quit → `stopAllServers` with
timeout → `killAllServers`.

Critical invariant: clients are keyed by `(languageId, workspacePath)`, and the binary map comes only from developer settings.

See `08-language-server-protocol.md`.

## 11. Workspace search

Query → `SearchState` → Search Kit index (`SearchIndexer`) → async result batches →
`FindNavigatorView`; replace writes files directly.

## 12. Finder handoff

Finder extension writes paths to app-group defaults and opens the app → `AppDelegate` polls
every second → document controller opens the paths.

## 13. External file change

FSEvents → `CEWorkspaceFileManager` rebuild + observer notification; `NSFilePresenter` reloads
open documents; `.git` events refresh source-control state.

## 14. Extension UI

ExtensionKit discovers `codeedit.extension` → `ExtensionInfo` queries the extension process over
XPC → `NavigatorTab`/`InspectorTab` add cases → `ExtensionSceneView` hosts an
`EXHostViewController` scene with environment publishing.

## Highest-risk change areas

| Area | Why |
|---|---|
| `WorkspaceDocument.initWorkspaceState` | Every per-project subsystem is wired here |
| `CEWorkspaceFileManager` | Shared by navigator, Git, editor tabs, extensions |
| `EditorManager`/`Editor` | Tab and split invariants; broad UI observation |
| `CodeFileView` | Every editor setting, provider, coordinator and undo binding |
| `CodeFileDocument` | Text storage, encoding, autosave, LSP document identity |
| `LSPService` | Process lifecycle, document sync, shutdown |
| `GitClient` | Shell execution and string parsing |
| `Settings`/`SettingsData` | Global state read everywhere; schema changes affect persistence |
| `EditorStateRestoration` | SQLite schema; migrations must never be removed |
