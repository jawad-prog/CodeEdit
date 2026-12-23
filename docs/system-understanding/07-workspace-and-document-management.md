# 07 — Workspace and Document Management

Status: VERIFIED from source. Lifecycle ordering INFERRED where AppKit internals are not visible.

## Document classes

The app uses AppKit's `NSDocument` architecture with two document kinds:

| Class | File | Represents | Registered by |
|---|---|---|---|
| `WorkspaceDocument` | `Features/Documents/WorkspaceDocument/WorkspaceDocument.swift` | A folder opened as a project | `Info.plist` document type `public.folder`, `NSDocumentClass = WorkspaceDocument` |
| `CodeFileDocument` | `Features/Documents/CodeFileDocument/CodeFileDocument.swift` | A text file | `Info.plist` document types with `NSDocumentClass = CodeFileDocument` |

`CodeEditDocumentController` (`Features/Documents/Controllers/CodeEditDocumentController.swift`)
is the `NSDocumentController` subclass. It overrides open/new/remove behavior and is the
process-wide registry of documents.

`WorkspaceDocument` is `@objc(WorkspaceDocument)`, `NSDocument`, `ObservableObject` and
`NSToolbarDelegate`. Its `isDocumentEdited` is hard-coded `false`; edited state belongs to the
file documents. Its `write(to:ofType:)` is a no-op.

`CodeFileDocument` is `@objc(CodeFileDocument)`, `NSDocument`, `ObservableObject` and
`LanguageServerDocument`.

## Workspace object graph

```mermaid
flowchart TD
    WD[WorkspaceDocument NSDocument]
    WD --> WFM[CEWorkspaceFileManager]
    WD --> EM[EditorManager]
    WD --> SB[StatusBarViewModel]
    WD --> UA[UtilityAreaViewModel]
    WD --> SS[SearchState]
    WD --> OQ[OpenQuicklyViewModel]
    WD --> CP[QuickActionsViewModel]
    WD --> SCM[SourceControlManager]
    WD --> TM[TaskManager]
    WD --> WSM[CEWorkspaceSettings]
    WD --> UR[UndoManagerRegistration]
    WD --> NP[NotificationPanelViewModel]
    WD --> TNH[TaskNotificationHandler]
    WD --> LM[WorkspaceNotificationModel]
    WFM --> WF[CEWorkspaceFile tree]
    WFM --> FSE[DirectoryEventStream FSEvents]
    WFM --> SCM
    EM --> EL[EditorLayout]
    EL --> ED[Editor]
    ED --> EI[EditorInstance tabs]
    EI --> CF[CodeFileDocument]
    SCM --> GC[GitClient]
    GC --> SC[ShellClient]
```

All of these are created in `initWorkspaceState` (`WorkspaceDocument.swift` lines 134-172).

## CEWorkspaceFileManager

`Features/CEWorkspace/Models/CEWorkspaceFileManager.swift` is the file-tree cache.

Design (from its own documentation and code):
- Lazy: only directories needed by UI are loaded and cached. It starts with the workspace root and
  its immediate children.
- `flattenedFileItems: [String: CEWorkspaceFile]` maps relative path/id to object.
- `childrenMap: [String: [String]]` maps a directory id to child ids.
- `getFile(_:createIfNotFound:)` drills down, loading intermediate directories as needed, and can
  create an item for a new file if its parent is cached.
- `childrenOfFile(_:)` loads children on demand.
- `createChild(_:forParent:)` builds ids relative to the parent, which handles symlinks.
- Ignored names default to `.DS_Store`.
- `cleanUp()` cancels FSEvents and resets the cache to the root item.

`CEWorkspaceFile` (`Models/CEWorkspaceFile.swift`) is a reference type representing any file,
directory or symlink. It is `Codable`, `Comparable`, `Hashable`, `Identifiable` and
`EditorTabRepresentable`. It carries:
- `id` (relative path), `url`, lazy `resolvedURL`, weak `parent`.
- `isFolder`, `isEmptyFolder`, `isRoot`, `doesExist`.
- `fileDocument: CodeFileDocument?` (weak) plus a publisher.
- `gitStatus` and `staged` for navigator decoration.
- File-type-derived SF Symbol icon and color.

`loadCodeFile()` creates `CodeFileDocument(contentsOf:ofType:)`, registers it with
`CodeEditDocumentController.shared.addDocument`, and stores it on the file object.

## Filesystem monitoring

`DirectoryEventStream` (`Models/DirectoryEventStream.swift`) wraps the FSEvents C API:
- `FSEventStreamCreate` with file-level events, extended data and no defer.
- Runs on a global dispatch queue, debounced at 0.1 s by default.
- Maps flags to `FSEvent` values: created, cloned, modified, removed, renamed, owner changed,
  root changed, directory changed.

`CEWorkspaceFileManager+DirectoryEvents.swift` consumes events on the main queue:
- Finds the cached parent of the changed path.
- For create/clone/remove/rename, calls `rebuildFiles(fromItem:)` and notifies observers.
- Ignores pure modification/owner changes for the tree.
- `rootChanged` is a TODO (`#1880`).
- When source control is enabled and `refreshStatusLocally` is on, `handleGitEvents` inspects
  `.git/index`, `.git/refs/stash`, `.git/refs/heads`, `.git/HEAD`, `.git/config` and `.git`
  existence to refresh changed files, stash, branches, current branch, remotes or repository
  validity.

Observers conform to `CEWorkspaceFileManagerObserver` and are held weakly in an
`NSHashTable`. `UndoManagerRegistration` is one observer. `notifyObservers(updatedItems:)` is in
`CEWorkspaceFileManager+DirectoryEvents.swift` lines 185-205.

`CodeFileDocument` also participates in AppKit's `NSFilePresenter` machinery:
`presentedItemDidChange()` checks the modification date and reloads the file on the main queue if
the document is not edited (`CodeFileDocument.swift` lines 254-275).

## File operations

Implemented in `CEWorkspaceFileManager+FileManagement.swift`:
- `addFolder(folderName:toFile:)`
- `addFile(fileName:toFile:useExtension:contents:)`
- `trash(file:)`
- `delete(file:confirmDelete:)`
- `batchDelete(files:confirmDelete:)`
- `duplicate(file:)`
- `move(file:to:)`
- `copy(file:to:)`

These operate on the real filesystem, rebuild the cached tree, notify observers and return the
cached `CEWorkspaceFile`. Name collisions get numeric suffixes. The project navigator menu
(`ProjectNavigatorMenuActions.swift`) drives them from the UI, along with new-file-from-clipboard,
new-folder-from-selection, rename and show-in-Finder.

## Editor tab and split management

- `EditorManager` owns the layout tree and active editor.
- `EditorLayout` is `one(Editor)` or `horizontal/vertical(SplitViewData)` with methods to find,
  flatten, gather open files and close tabs.
- `Editor` owns an `OrderedSet<EditorInstance>` of tabs and a `Deque<CEWorkspaceFile>` history.
  Its `tabs` `didSet` maintains the selected tab when tabs are added/removed.
- `EditorInstance` is one open tab and persists cursor/scroll/find state.
- `EditorManager.openTab(item:in:asTemporary:)` is the main entry point.
- Opening a tab calls `Editor.openFile(item:)` → `CEWorkspaceFile.loadCodeFile()` →
  `CodeFileDocument` init. A file document is created once and shared by all tabs for that file.
- Closing a tab calls `canCloseTab` (asks the document to save/discard/cancel), updates history,
  clears the change count, closes the document and nils the file's document reference.

## Multiple documents and windows

| Situation | Result |
|---|---|
| User opens a folder | One `WorkspaceDocument` and one workspace `NSWindow` |
| User opens a second folder | Second `WorkspaceDocument` and second window |
| User opens a file that is inside an open workspace | No new document or window; a tab opens in the nearest workspace |
| User opens a file outside any workspace | `CodeFileDocument` with its own `NSWindow` (`makeWindowControllers`) |
| User opens the same file twice | `NSDocumentController` reuses the existing document; a tab for the same `CEWorkspaceFile` is reused |

`CodeEditWindowController` creates exactly one window controller per workspace. It also owns
child panels for quick open and the command palette, plus an optional workspace-settings sheet.

## Unsaved changes and closing

- `CodeFileDocument.isDocumentEdited` comes from `NSDocument` change counting.
  `updateChangeCount` overrides publish changes through `isDocumentEditedPublisher` when autosave
  is off.
- The workspace window's edited dot is maintained by `listenToDocumentEdited` in
  `CodeEditWindowControllerExtensions.swift`.
- `WorkspaceDocument.shouldCloseWindowController` iterates edited open files, calls
  `canClose` on each and aborts if the user cancels. It then invokes the original selector with
  the final clean/dirty result.
- `Editor.canCloseTab` does the same for a single tab.
- `CodeEditDocumentController.removeDocument` closes the LSP workspace when a workspace document
  is removed, and applies `general.reopenWindowAfterClose` when the last document is gone.

## Autosave and recovery

- `WorkspaceDocument.autosavesInPlace` is `false`.
- `CodeFileDocument.autosavesInPlace` follows `general.isAutoSaveOn`. When enabled,
  `scheduleAutosaving()` debounces autosave by 2 seconds and cancels pending timers if there are
  no unautosaved changes.
- No crash-recovery journal exists in the repo. Recovery relies on AppKit document restoration
  plus the workspace/editor state stores.
- `NSQuitAlwaysKeepsWindows` is forced on at launch, enabling window restoration on normal quit.

## Workspace restoration

`WorkspaceDocument.workspaceState` is a computed dictionary in `UserDefaults.standard`, keyed by
`workspaceState-<fileURL.absoluteString>` (`WorkspaceDocument.swift` lines 22-31). Keys are
defined in `WorkspaceStateKey`:

```
utilityAreaCollapsed, utilityAreaMaximized, utilityAreaHeight,
openTabs, workspaceWindowSize, splitViewWidth,
navigatorCollapsed, inspectorCollapsed, toolbarCollapsed
```

- `openTabs` is JSON-encoded `EditorRestorationState` (active editor id + full `EditorLayout`).
- Restoration re-resolves saved URLs against the live file manager and drops missing files
  (`EditorLayout+StateRestoration.swift`).
- Window size and split positions are saved by `WorkspaceView`/`CodeEditSplitViewController`.
- Per-file cursor and scroll state is saved separately in `editor-restoration.db` through
  `EditorStateRestoration`.

## Persistence mechanisms relevant to workspaces

| Store | Scope | Data |
|---|---|---|
| `~/Library/Application Support/CodeEdit/settings.json` | Global | App settings and workspace defaults |
| `<workspace>/.codeedit/settings.json` | Workspace | Project settings and tasks |
| `UserDefaults` key `workspaceState-<url>` | Per workspace | Tabs, split width, panel state, window frame |
| `UserDefaults` key `recover.workspaces` | Global | Written at quit; no reader found |
| `~/Library/Application Support/CodeEdit/editor-restoration.db` | Global | Cursor/scroll per file |
| AppKit saved window frames | Per window | `NSWindow Frame <path>` |
| `~/Library/Application Support/CodeEdit/Themes` | Global | User themes |
| Keychain | Global | Source-control access tokens |

## Workspace lifecycle

```mermaid
stateDiagram-v2
    [*] --> Created: NSDocumentController creates WorkspaceDocument
    Created --> Reading: read(from:url)
    Reading --> Initialized: initWorkspaceState(url)
    Initialized --> WindowMade: makeWindowControllers()
    WindowMade --> Open: window shown, tabs restored
    Open --> Open: file events / edits / git refresh
    Open --> Closing: window close or app quit
    Closing --> SaveCheck: shouldCloseWindowController
    SaveCheck --> Closing: user saved/discarded all
    SaveCheck --> Open: user cancelled
    Closing --> Persisted: save editor + utility state
    Persisted --> [*]: document removed, LSP workspace closed
```

No source files were modified during this investigation.
