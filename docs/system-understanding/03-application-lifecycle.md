# 03 — Application Lifecycle

Status: VERIFIED from source. Runtime ordering is INFERRED where AppKit/SwiftUI internals are not visible in this repo.

## Entry point

`CodeEdit/CodeEditApp.swift`:

```swift
@main
struct CodeEditApp: App {
    @NSApplicationDelegateAdaptor var appdelegate: AppDelegate
    @ObservedObject var settings = Settings.shared
    let updater: SoftwareUpdater = SoftwareUpdater()

    init() {
        ServiceContainer.register(LSPService())
        _ = CodeEditDocumentController.shared
        NSMenuItem.swizzle()
        NSSplitViewItem.swizzle()
    }

    var body: some Scene {
        Group {
            WelcomeWindow(...)
            ExtensionManagerWindow()
            AboutWindow(...)
            SettingsWindow().commands { CodeEditCommands() }
        }
        .environment(\.settings, settings.preferences)
    }
}
```

Notable facts:
- There is no SwiftUI `WindowGroup` for workspaces. Workspace windows are created by AppKit
  through `NSDocument`/`NSWindowController`.
- `CodeEditDocumentController.shared` is forced to exist before scenes.
- `NSMenuItem.swizzle()` and `NSSplitViewItem.swizzle()` are process-wide AppKit patches
  (`WindowCommands/Utils/CommandsFixes.swift`, `Settings/Models/SettingsSidebarFix.swift`).
- The `CodeEditCommands` menu set is attached to the Settings scene declaration, but SwiftUI
  `Commands` are app-wide.

## Normal launch sequence

```mermaid
sequenceDiagram
    participant OS as macOS
    participant App as CodeEditApp
    participant Del as AppDelegate
    participant DC as CodeEditDocumentController
    participant LSP as LSPService
    participant UI as SwiftUI scenes

    OS->>App: main()
    App->>App: init()
    App->>LSP: ServiceContainer.register(LSPService())
    App->>DC: shared (NSDocumentController init)
    App->>App: NSMenuItem.swizzle(), NSSplitViewItem.swizzle()
    App->>UI: build scenes (Welcome, Extensions, About, Settings)
    OS->>Del: applicationDidFinishLaunching
    Del->>Del: enableWindowSizeSaveOnQuit()
    Del->>Del: applyAppearance()
    Del->>Del: checkForFilesToOpen()
    Del->>UI: NSApp.closeWindow(.welcome, .about)
    Del->>Del: async: inspect restored windows
    alt restored windows exist
        Del->>Del: needToHandleOpen = false
    else no restored workspace windows
        Del->>Del: handleOpen() per reopenBehavior
    end
```

### `applicationDidFinishLaunching`

`AppDelegate.swift`:
1. `enableWindowSizeSaveOnQuit()` sets `NSQuitAlwaysKeepsWindows = true`.
2. Applies the configured appearance.
3. `checkForFilesToOpen()` starts a 1-second polling loop that reads the shared app-group
   `UserDefaults` key `openInCEFiles`, opens each `;`-separated path, then removes the key.
4. Closes welcome/about scenes that SwiftUI created.
5. On the next main queue turn, decides whether to call `handleOpen()`:
   - It counts `NSApp.windows` against `NSApp.openSwiftUIWindows` (windows whose identifier maps
     to a `SceneID`). If more windows exist, AppKit restored document windows, so it does not
     call `handleOpen()`.
   - A `--open <path>` command-line argument opens that path and suppresses `handleOpen()`.
   - `handleOpen()` follows `Settings.general.reopenBehavior`: `.welcome`, `.openPanel` or
     `.newDocument`.

## What happens when a file is opened

Two routes exist.

### Route A: file belongs to an already-open workspace

`CodeEditDocumentController.openDocument(withContentsOf:display:completionHandler:)`
(`CodeEditDocumentController.swift` lines 78-100) first calls
`openFileInExistingWorkspace(url:)` (lines 105-122):

1. Ignore directories.
2. Sort open `WorkspaceDocument`s by shared path components with the URL.
3. For the nearest workspace, call `workspaceFileManager.getFile(path, createIfNotFound: true)`.
4. If found, call `editorManager.openTab(item:)`, show the workspace window, and return `true`.
5. No `NSDocument` is created for the file in this case.

### Route B: a standalone document

If no workspace claims the file, `super.openDocument(withContentsOf:...)` runs. AppKit selects
the document class from `CodeEdit/Info.plist` `CFBundleDocumentTypes`:
- `public.folder` → `WorkspaceDocument`
- source/text types → `CodeFileDocument`

`CodeFileDocument.read(from:ofType:)` decodes the file with `NSString.stringEncoding` against
`FileEncoding.allCases`, stores an `NSTextStorage` in `content`, and posts
`CodeFileDocument.didOpenNotification`. `LSPService` observes that notification and starts or
reuses a language server, then sends `textDocument/didOpen`.

Standalone documents get `CodeFileDocument.makeWindowControllers()`, which creates an
`NSWindow` hosting `WindowCodeFileView` (`CodeFileDocument.swift` lines 115-137).

## What happens when a project directory is opened

1. AppKit creates `WorkspaceDocument` and calls `read(from:ofType:)`.
2. `initWorkspaceState(_:)` (`WorkspaceDocument.swift` lines 134-172):
   - normalizes the URL to end in `/`;
   - sets `fileURL` and `displayName`;
   - creates `SourceControlManager`;
   - creates `CEWorkspaceFileManager` (loads root children, starts FSEvents);
   - creates `SearchState`, `OpenQuicklyViewModel`, `QuickActionsViewModel`,
     `CEWorkspaceSettings`, `TaskManager`;
   - attaches `UndoManagerRegistration` as a file-manager observer;
   - restores editor layout and utility area state from `UserDefaults`.
3. `makeWindowControllers()` creates an `NSWindow` (1400×900 default, restored frame if saved)
   and a `CodeEditWindowController`.
4. `CodeEditWindowController.init` builds `CodeEditSplitViewController` and the AppKit toolbar,
   registers command-palette commands, and shows the window.

## Finder and URL-scheme opens

`AppDelegate.application(_:open urls:)` handles incoming URLs. It splits `url.path` on `:` and
interprets the result as `{filepath}:{line}:{column}`:

- `codeedit://file/{filepath}:{line}:{column}` is the documented form
  (`CodeEdit/Info.plist` declares the `codeedit` scheme).
- A plain file URL also works in practice because its path has no colon fields; line and column
  default to 0/1.
- The file is opened through `CodeEditDocumentController.openDocument(withContentsOf:display:)`.
- When it is a `CodeFileDocument` and a line is present, `openOptions` carries the initial
  cursor position, consumed by `CodeFileView.init`.

Finder "Open in CodeEdit" does **not** use this path. The Finder Sync extension writes paths to
the shared app-group defaults and launches the app; `checkForFilesToOpen()` polls them. See
`14-extensions-and-finder-integration.md`.

## Window restoration

Three independent mechanisms exist:

| Mechanism | Data | Owner |
|---|---|---|
| AppKit document/window restoration | `NSQuitAlwaysKeepsWindows` plus saved window frames | AppKit |
| Workspace UI state | `UserDefaults` key `workspaceState-<file URL>`: open tabs JSON, split width, panel collapse, utility area size, toolbar state | `WorkspaceDocument` + `WorkspaceStateKey` |
| Per-file cursor and scroll | SQLite `editor-restoration.db` through GRDB | `EditorStateRestoration` |

`WorkspaceDocument.workspaceState` is computed from `UserDefaults.standard` on every access
(`WorkspaceDocument.swift` lines 22-31). Editor layout restoration is implemented in
`EditorLayout+StateRestoration.swift`.

## Termination

`AppDelegate.applicationShouldTerminate` (`AppDelegate.swift` lines 141-161):

```mermaid
sequenceDiagram
    participant OS as macOS
    participant Del as AppDelegate
    participant DC as CodeEditDocumentController
    participant WS as WorkspaceDocument
    participant LSP as LSPService
    participant TM as TaskManager

    OS->>Del: applicationShouldTerminate
    Del->>Del: store open workspace paths in UserDefaults (recover.workspaces)
    alt all documents clean
        Del->>TM: terminateTasks() (SIGINT running tasks)
        Del->>LSP: terminateLanguageServers()
        Del-->>OS: .terminateLater
        LSP->>LSP: stopAllServers() with 2s timeout
        alt timeout
            LSP->>LSP: killAllServers() (SIGKILL)
        end
        LSP->>OS: reply(toApplicationShouldTerminate: true)
    else some documents edited
        Del->>DC: closeAllDocuments(delegate: self, didCloseAllSelector: ...)
        DC->>WS: shouldCloseWindowController
        WS->>WS: ask each edited CodeFileDocument canClose
        WS-->>DC: all clean or cancelled
        DC->>Del: documentController(_:didCloseAll:contextInfo:)
        Del->>TM: terminateTasks()
        Del->>LSP: terminateLanguageServers()
        Del-->>OS: .terminateLater
    end
```

Details:
- `WorkspaceDocument.isDocumentEdited` is always `false`; the workspace delegates edited state
  to its open `CodeFileDocument`s (`WorkspaceDocument.swift` lines 93-95,
  `shouldCloseWindowController` lines 217-269).
- `CodeEditWindowController` mirrors edited state into the window's edited dot by listening to
  tab file documents (`CodeEditWindowControllerExtensions.swift` lines 36-81).
- `terminateTasks()` sends `SIGINT` through `TaskManager.stopAllTasks()`.
- `terminateLanguageServers()` posts an activity notification, waits at most 2 seconds for
  `stopAllServers()`, otherwise sends `SIGKILL`, then always replies `true`.
- `applicationShouldTerminateAfterLastWindowClosed` returns `false`; closing the last window
  does not quit. `CodeEditDocumentController.removeDocument` applies
  `general.reopenWindowAfterClose` instead (welcome / quit / nothing).
- `applicationWillTerminate` is empty.
- `recover.workspaces` is written but no reader exists in this repository. The key appears to be
  legacy or planned. Marked UNKNOWN whether an external package reads it.

## Reopen behavior

`applicationShouldHandleReopen` returns `false` and either calls `handleOpen()` when no window is
visible, or deminiaturizes the first miniaturized window. `applicationShouldOpenUntitledFile`
returns `false`.
