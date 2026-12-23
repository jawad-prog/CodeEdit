# 19 — Cross-Module Data Flow

Status: VERIFIED step-by-step from source. Where a step crosses an external package or an AppKit internal, it is marked INFERRED.

## A. Opening a workspace

Trigger: open panel, Welcome window, Finder folder association, or recent project.

```mermaid
sequenceDiagram
    participant User
    participant Panel as NSOpenPanel / Welcome
    participant DC as CodeEditDocumentController
    participant NSDC as NSDocumentController
    participant WD as WorkspaceDocument
    participant WFM as CEWorkspaceFileManager
    participant WC as CodeEditWindowController
    participant SV as CodeEditSplitViewController
    participant WV as WorkspaceView

    User->>Panel: choose folder
    Panel->>DC: openDocument(withContentsOf: url)
    DC->>DC: openFileInExistingWorkspace(url) -> false for folder
    DC->>NSDC: super.openDocument(...)
    NSDC->>WD: create + read(from: url, ofType: folder)
    WD->>WD: initWorkspaceState(url)
    WD->>WFM: init(folderUrl, ...)
    WFM->>WFM: loadChildrenForFile(root)
    WFM->>WFM: DirectoryEventStream starts FSEvents
    WD->>WD: create SearchState, Git, tasks, settings, editor manager
    WD->>WD: restore editor/utility state from UserDefaults
    NSDC->>WD: makeWindowControllers()
    WD->>WC: CodeEditWindowController(window, workspace)
    WC->>SV: CodeEditSplitViewController(workspace, ...)
    SV->>WV: NSHostingController(WorkspaceView)
    WC->>WC: setupToolbar()
    WD-->>User: window shown
```

Evidence: `CodeEditDocumentController.swift`, `WorkspaceDocument.swift` (`read`, `initWorkspaceState`, `makeWindowControllers`), `CodeEditWindowController.swift`, `CodeEditSplitViewController.swift`.

## B. Editing a source file

```mermaid
sequenceDiagram
    participant User
    participant TV as TextView
    participant TS as NSTextStorage
    participant HL as Highlighter
    participant TSit as TreeSitterClient
    participant CC as CombineCoordinator
    participant CFD as CodeFileDocument
    participant LSPC as LSPContentCoordinator
    participant LSP as LanguageServer
    participant STP as SemanticTokenHighlightProvider
    participant UI as Editor UI

    User->>TV: type / paste / delete
    TV->>TS: replace characters
    TV->>TV: update selection, layout visible lines
    TS->>HL: text change
    HL->>TSit: query visible range
    TSit-->>HL: tree-sitter captures
    HL->>TV: apply attributes
    TS->>CC: text update publisher
    CC->>CFD: updateChangeCount(.changeDone)
    TV->>LSPC: will/didReplaceContents
    LSPC->>LSP: documentChanged (250 ms chunks)
    LSP->>STP: documentDidChange
    STP->>LSP: semanticTokens/full or delta
    LSP-->>STP: tokens
    STP-->>HL: invalidated index set
    HL->>UI: redraw highlighted range
```

Evidence: `CodeFileView.swift`, `CodeFileDocument.swift`, `EditorInstance.swift`,
`LSPContentCoordinator.swift`, `SemanticTokenHighlightProvider.swift`, and the pinned
CodeEditSourceEditor/TextView sources.

## C. Running a workspace task

```mermaid
sequenceDiagram
    participant UI as Task toolbar
    participant TM as TaskManager
    participant AT as CEActiveTask
    participant V as CEActiveTaskTerminalView
    participant LP as SwiftTerm LocalProcess
    participant SH as /bin/zsh -lic
    participant AV as ActivityViewer / NotificationCenter

    UI->>TM: executeActiveTask()
    TM->>TM: selected CETask from CEWorkspaceSettingsData.tasks
    TM->>AT: reuse or create CEActiveTask
    AT->>AV: post "Running <task>" notification
    AT->>V: output view
    V->>LP: startProcess(shell, ["-lic", command], env, cwd)
    LP->>SH: fork/exec PTY
    SH-->>V: stdout/stderr bytes
    V->>V: render terminal buffer
    SH-->>LP: exit status
    LP->>V: processTerminated
    V->>AT: handleProcessFinished(status)
    AT->>AV: update + delayed delete notification
```

Evidence: `TaskManager.swift`, `CEActiveTask.swift`, `CEActiveTaskTerminalView.swift`,
`UtilityAreaDebugView.swift`, `ActivityViewer/*`.

## D. Git stage and commit

```mermaid
sequenceDiagram
    participant UI as Source Control navigator
    participant SCM as SourceControlManager
    participant GC as GitClient
    participant SC as ShellClient
    participant Z as /bin/zsh -lic
    participant G as git
    participant WFM as CEWorkspaceFileManager
    participant OV as Project navigator

    UI->>SCM: add(files) / commit(message)
    SCM->>GC: add / commit
    GC->>SC: run("cd <dir>;git ...")
    SC->>Z: spawn
    Z->>G: git command
    G-->>Z: output
    Z-->>SC: pipe output
    SC-->>GC: string
    GC->>GC: processCommonErrors
    SCM->>GC: getStatus()
    GC-->>SCM: changedFiles
    SCM->>WFM: refreshStatusInFileManager()
    WFM->>WFM: set gitStatus on CEWorkspaceFile
    WFM->>OV: notifyObservers(updatedItems)
    OV->>OV: reload affected rows
```

Evidence: `SourceControlManager+GitClient.swift`, `GitClient.swift`, `GitClient+Status.swift`,
`ShellClient.swift`, `CEWorkspaceFileManager+DirectoryEvents.swift`.

## E. Finder "Open in CodeEdit"

1. Finder loads `OpenWithCodeEdit.appex`; `CEOpenWith.init` monitors mounted volumes.
2. User right-clicks → "Open in CodeEdit" (`menu(for:)` checks shared default `enableOpenInCE`).
3. `openInCodeEditAction` joins selected paths with `;` and writes `openInCEFiles` to the app-group suite.
4. `NSWorkspace.open([], withApplicationAt: CodeEdit, ...)` launches/activates the app.
5. `AppDelegate.checkForFilesToOpen` polls the same suite every second, opens each path through the document controller, and removes the key.

Evidence: `OpenWithCodeEdit/FinderSync.swift`, `AppDelegate.swift` lines 209-241.

## F. Language server install vs start

Intended flow (INFERRED from UI and models):

```
Settings → Language Servers → RegistryManager downloads Mason registry
→ user installs item → PackageManagerInstallOperation runs npm/cargo/pip/go/gem/github
→ binary placed in ~/Library/Application Support/CodeEdit/Language Servers
→ SettingsData.LanguageServerSettings.installedLanguageServers records it
→ LSPService starts it for a document
```

Actual flow in this checkout:

```
... → installedLanguageServers records it
→ LSPService reads only developerSettings.lspBinaries
→ no server starts unless the user manually enters a binary path
```

The last two steps are the integration gap. Evidence: `LSPService.swift` lines 124-140,
`RegistryManager.swift`, `LanguageServerSettings.swift`.

## G. External file change

1. FSEvents delivers an event to `DirectoryEventStream`.
2. `CEWorkspaceFileManager.fileSystemEventReceived` runs on the main queue.
3. `rebuildFiles(fromItem:)` updates cached children and notifies observers.
4. `UndoManagerRegistration.fileManagerUpdated` drops undo stacks for files no longer open.
5. If the file is open as a `CodeFileDocument`, AppKit's `NSFilePresenter` calls
   `presentedItemDidChange`; if the document is not edited and the modification date changed,
   it re-reads the file on the main queue, posting `didOpenNotification` again.
6. Git status refreshes if `.git` changed.
7. The project navigator and open editor tabs update from published model changes.

Evidence: `DirectoryEventStream.swift`, `CEWorkspaceFileManager+DirectoryEvents.swift`,
`CodeFileDocument.swift` lines 245-284, `UndoManagerRegistration.swift`.

## H. Theme change

1. User selects a theme in Settings.
2. `ThemeModel.selectedTheme` changes and mirrors the name into `Settings.theme`.
3. `Settings` publishes `preferences`; it saves to JSON after 2 seconds.
4. SwiftUI views observing `ThemeModel`/settings recompute `CodeFileView.currentTheme`,
   `EditorTheme`, terminal ANSI colors and cursor/selection colors.
5. `SourceEditorConfiguration` changes, `SourceEditor.updateNSViewController` diffs it and calls
   `controller.reloadUI()`.

Evidence: `ThemeModel.swift`, `Theme.swift`, `CodeFileView.swift`, `TerminalEmulatorView.swift`,
`SourceEditor.swift`.

## I. Workspace search and replace

```mermaid
flowchart LR
    Q[User query] --> SS[SearchState]
    SS --> SI[SearchIndexer SKIndex]
    SI --> AS[AsyncManager search stream]
    AS --> SR[SearchResultModel]
    SR --> FV[FindNavigatorView]
    SS --> FR[findAndReplace]
    FR --> FS[File system writes]
```

- `SearchState` is created with an in-memory Search Kit index and indexes the workspace.
- `SearchIndexer` wraps `SKIndex` and a serial modify queue.
- Search results stream back in batches through `SearchIndexer.AsyncManager`.
- Replacement writes files directly (`replaceOccurrencesInFile`, `replaceRange`).
- Open `CodeFileDocument`s are not explicitly notified after a workspace replace; they rely on
  `NSFilePresenter` external-change handling. This is INFERRED.

Evidence: `WorkspaceDocument+SearchState.swift`, `SearchIndexer*.swift`,
`WorkspaceDocument+FindAndReplace.swift`.

## J. Closing a workspace and quitting

1. User closes the window → `CodeEditWindowController.windowShouldClose` tears down child panels,
   split view children, content controller and workspace reference.
2. `WorkspaceDocument.close()` saves editor/utility restoration state, cancels Combine
   subscriptions, nils models, cleans the file manager and workspace settings.
3. `CodeEditDocumentController.removeDocument` shuts down LSP clients for the workspace path and
   decides whether to show Welcome or quit.
4. On app quit, `AppDelegate.applicationShouldTerminate` saves workspace paths, asks edited files
   to close, interrupts tasks, and shuts down language servers with a timeout.

Evidence: `CodeEditWindowController.swift`, `WorkspaceDocument.swift`,
`CodeEditDocumentController.swift`, `AppDelegate.swift`.

## Cross-cutting observations

- `WorkspaceDocument` is the hub: every major subsystem is created in one function.
- SwiftUI views mostly read models; mutations usually go through managers on the main actor.
- External processes (git, shells, LSPs) are all separate process trees, and their lifecycle is handled by different owners (shell/task managers, LSP service, AppKit).
- Persistence happens at four different layers (settings JSON, workspace JSON, UserDefaults, SQLite), with no single transaction boundary.
