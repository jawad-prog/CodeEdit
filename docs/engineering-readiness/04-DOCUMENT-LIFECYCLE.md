# 04 — Document Lifecycle

Status: source-validated. Runtime races are marked. No document was opened, edited or closed in this environment.

## Ownership model

| Object | Role | Lifecycle owner |
|---|---|---|
| `WorkspaceDocument` | Folder document; owns per-workspace services | `NSDocumentController` |
| `CodeFileDocument` | One text file; owns `NSTextStorage` | `NSDocumentController` while open; `CEWorkspaceFile.fileDocument` while a tab exists |
| `CEWorkspaceFile` | Tree node; weak reference to its file document | `CEWorkspaceFileManager` cache |
| `EditorInstance` | One tab; references `CEWorkspaceFile` | `Editor.tabs` (`OrderedSet`) |
| `CEUndoManager` | Undo stack per file path | `UndoManagerRegistration` (workspace-scoped) |
| `LSPContentCoordinator` | Forwards edits to LSP | `CodeFileDocument.languageServerObjects` |
| `TerminalCache` | Keeps terminal views/shells alive | Global singleton |

```mermaid
flowchart TD
    NSDC[NSDocumentController]
    WD[WorkspaceDocument]
    WFM[CEWorkspaceFileManager]
    WF[CEWorkspaceFile]
    CFD[CodeFileDocument]
    ED[Editor]
    EI[EditorInstance]
    UR[UndoManagerRegistration]
    LSP[LSPService]

    NSDC --> WD
    NSDC --> CFD
    WD --> WFM
    WD --> ED
    WD --> UR
    WFM --> WF
    WF -. weak .-> CFD
    ED --> EI
    EI --> WF
    CFD --> LSP
    UR --> UNDO[CEUndoManager per path]
```

## Validated paths

### Opening

- Folder: `WorkspaceDocument.read` → `initWorkspaceState` → `makeWindowControllers`.
- File inside a workspace: `CodeEditDocumentController.openFileInExistingWorkspace` returns
  early after opening a tab. The `completionHandler` is **not** called
  (`CodeEditDocumentController.swift` lines 78-100 and 105-122).
- Standalone file: `super.openDocument` → `CodeFileDocument.read` → `makeWindowControllers`.

### Editing and dirty state

- `TextView` edits `CodeFileDocument.content`.
- `CombineCoordinator.textUpdatePublisher` → `CodeFileView` sink → `updateChangeCount(.changeDone)`
  (`CodeFileView.swift` lines 98-104).
- `CodeFileDocument.updateChangeCount` publishes `isDocumentEdited` when autosave is off
  (`CodeFileDocument.swift` lines 200-220).
- `EditorTabCloseButton` and `CodeEditWindowController` subscribe to that publisher.

### Saving and autosave

- `CodeFileDocument.save` recreates the parent directory then calls `super.save`
  (`CodeFileDocument.swift` lines 293-308).
- `autosavesInPlace` and `autosavingFileType` read the global auto-save setting dynamically.
- `scheduleAutosaving` debounces by 2 seconds with `autosaveTimerLock`
  (`CodeFileDocument.swift` lines 222-243).
- `data(ofType:)` encodes with `sourceEncoding`; a nil encoding throws
  (`CodeFileDocument.swift` lines 141-147).

### Closing

- Tab close: `Editor.canCloseTab` → `NSDocument.canClose` if edited → `closeTab`.
- Window close: `CodeEditWindowController.windowShouldClose` tears down child controllers and nils
  `workspace`, returns `true`.
- Workspace close: `WorkspaceDocument.close` calls `super.close`, saves editor/utility state,
  cancels subscriptions and nils models (`WorkspaceDocument.swift` lines 182-200).
- Workspace removal: `CodeEditDocumentController.removeDocument` calls
  `lspService.closeWorkspace(path)` and decides Welcome vs Quit
  (`CodeEditDocumentController.swift` lines 124-142).

### Quit

`AppDelegate.applicationShouldTerminate` (`AppDelegate.swift` lines 141-161):
- If all documents clean: interrupt tasks, shut down LSP, return `.terminateLater`, reply from the LSP task.
- If dirty: `closeAllDocuments` with a delegate callback, return `.terminateLater`.
- `documentController(_:didCloseAll:)` only continues when `didCloseAll == true`
  (`AppDelegate.swift` lines 251-257).

## Findings

### DL-01: Asynchronous `canClose` treated as synchronous

Evidence:
- `WorkspaceDocument.shouldCloseWindowController` lines 241-258.
- `Editor.canCloseTab` lines 282-302.

```swift
let shouldClose = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
shouldClose.initialize(to: true)
defer { _ = shouldClose.move(); shouldClose.deallocate() }

editedCodeFile.canClose(
    withDelegate: self,
    shouldClose: #selector(document(_:shouldClose:contextInfo:)),
    contextInfo: shouldClose
)

guard shouldClose.pointee else { break }   // read immediately
```

`NSDocument.canClose(withDelegate:shouldClose:contextInfo:)` is allowed to complete asynchronously
(it may present a save panel). If it does:
- the pointer is read before the user answers;
- the pointer is deallocated by `defer` before the callback writes to it → use-after-free;
- Cancel cannot stop the loop;
- the final "all clean" decision can be wrong.

Confidence: **Confirmed code pattern; runtime consequence strongly suspected.**
Severity: **High.**
Required validation: macOS, edited document, save panel held open, then Cancel/Save.

### DL-02: Open-file completion handler skipped

`CodeEditDocumentController.openDocument(withContentsOf:display:completionHandler:)` returns
without invoking the handler when the file is absorbed into an existing workspace.

Callers: `AppDelegate.application(_:open:)` uses the handler to set the cursor position and show
alerts; Welcome's drop handler uses it to dismiss the window.

Impact: cursor position is not applied; errors are not shown; drop dismissal may depend on other
state.
Confidence: **Confirmed.**
Severity: **High** (functional correctness, not memory safety).

### DL-03: Quit cancellation may never reply

When `applicationShouldTerminate` returns `.terminateLater`, AppKit waits for
`NSApplication.reply(toApplicationShouldTerminate:)`. If the user cancels the save panel,
`didCloseAll` is `false`, and `documentController(_:didCloseAll:)` does nothing. No reply is sent.

Impact: the app can remain in a terminating state after a cancelled quit.
Confidence: **Code path confirmed; AppKit behavior strongly suspected.**
Severity: **High.**
Required validation: dirty document → Quit → Cancel → observe app state.

### DL-04: Workspace find/replace can overwrite unsaved buffers

`WorkspaceDocument+FindAndReplace.replaceOccurrencesInFile` reads the file from disk, replaces,
and writes it back atomically. It does not check whether a `CodeFileDocument` for that URL is open
or edited. `presentedItemDidChange` refuses to reload when `isDocumentEdited` is true
(`CodeFileDocument.swift` lines 254-272).

Possible outcomes:
- editor keeps stale content; a later save overwrites the replacement;
- autosave overwrites the replacement;
- replacement overwrites edits the user had not saved.

Confidence: **Strongly suspected.**
Severity: **High** (data loss).
Required validation: open dirty file, run workspace replace, observe buffer/disk, save.

### DL-05: Duplicate `didOpen` after external reload

`CodeFileDocument.read(from data:)` posts `didOpenNotification` on every read
(`CodeFileDocument.swift` line 176). `presentedItemDidChange` calls `read(from:fileURL:)` after an
external change. `LSPService` sends `textDocument/didOpen` again without a prior `didClose`.
`LanguageServerFileMap.addDocument` also resets the tracked version to 0.

Confidence: **Code confirmed; server impact strongly suspected.**
Severity: **Medium.**
Required validation: real language server, external file change, inspect server log.

### DL-06: LSP shutdown races with document activity

`LSPService.closeWorkspace` starts a `Task` and returns. It awaits `shutdown()` for each client
without a timeout, then removes clients. It does not cancel that workspace's
`eventListeningTasks`. Meanwhile open documents may still send changes or `didClose`.

Confidence: **Code confirmed; race consequence inferred.**
Severity: **Medium.**
Required validation: workspace with active LSP, close window while editing, inspect process list and logs.

### DL-07: Workspace close does not stop tasks or clear terminals

`WorkspaceDocument.close` nils `taskManager` and `utilityAreaModel` but does not call
`stopAllTasks` or clear `TerminalCache.shared`. Cached terminal views retain running shells.
`TaskManager.activeTasks` may retain task output views and processes.

Confidence: **Code confirmed; process lifetime strongly suspected.**
Severity: **Medium.**
Required validation: start a long task and a terminal, close the workspace, check `ps`.

### DL-08: Autosave timer not invalidated on close

`CodeFileDocument.close()` calls `super.close()` and posts `didClose`, but does not invalidate
`autosaveTimer`. The timer holds a weak reference, so a closed document will normally deallocate
and the timer becomes a no-op. If the document survives, a delayed autosave can run after close.

Confidence: **Confirmed code.**
Severity: **Low.**
Required validation: close a document with an autosave pending, observe timer/save.

### DL-09: `presentedItemDidChange` uses `DispatchQueue.main.sync`

If AppKit delivers the file-presenter callback on the main thread, the synchronous dispatch to main
deadlocks. If it is delivered on a background queue, the code is safe. The comment says it
intentionally blocks the presented-item thread.

Confidence: **Unverified** (depends on delivery queue).
Severity: **High if reachable.**
Required validation: external edit with a file open, with main-thread hang detection.

### DL-10: Restoration can drop all tabs when one saved file is missing

`EditorLayout+StateRestoration.fixEditor` calls `getFile(createIfNotFound: true)` and then
`try tab.file.loadCodeFile()`. A deleted file can produce a cached phantom item and a throwing load.
`restoreFromState` assigns `editorLayout` only after `fixRestoredEditorLayout` succeeds, so one
failure leaves the previous (empty) layout.

Confidence: **Code path confirmed; exact `getFile` behavior for missing files inferred.**
Severity: **Medium.**
Required validation: save tabs, delete one file on disk, relaunch, observe restoration.

### DL-11: Undo managers outlive closed tabs until a filesystem event

`UndoManagerRegistration` clears entries only when `CEWorkspaceFileManager` notifies and the file
has no `fileDocument`. Closing a tab sets `fileDocument = nil` but does not notify the file manager.

Confidence: **Confirmed.**
Severity: **Low** (memory retention, not correctness).

## Data-loss matrix

| Scenario | Unsaved edits lost? | Confidence |
|---|---|---|
| Workspace replace on a dirty file | Yes, possible | Strongly suspected |
| Cancel quit after `.terminateLater` | App hang, not necessarily loss | Strongly suspected |
| `canClose` pointer race | Wrong close decision possible | Strongly suspected |
| External reload duplicate didOpen | Not data loss; LSP state corruption | Strongly suspected |
| Close workspace with running task | Process leak, output loss | Strongly suspected |
| Autosave after close | Possible late write | Low confidence |

## Existing tests

| Test | Covers |
|---|---|
| `CodeFileDocumentTests` | UTF-8 read/write and edit notifications |
| `EditorStateRestorationTests` | SQLite create/save/load/corruption recovery |
| `UndoManagerRegistrationTests` | Manager registration/cleanup |
| `DocumentsUnitTests` | Split view behavior only |
| `LanguageServer+CodeFileDocument` | LSP open/close/change notifications |

Missing: close/save race tests, quit cancellation, workspace replace with dirty buffers, restoration
with deleted files, task/terminal cleanup, autosave-after-close, main-thread `presentedItemDidChange`.

## Recommended validation order

1. DL-03 quit cancellation (highest user impact, simple to reproduce).
2. DL-01 `canClose` pointer behavior.
3. DL-04 replace vs dirty buffer.
4. DL-02 completion handler.
5. DL-06/DL-07 LSP and task cleanup.
6. DL-05 duplicate didOpen.
7. DL-09 deadlock.
8. DL-08/DL-10/DL-11.

Procedures: `10-MACOS-VALIDATION-RUNBOOK.md`.
