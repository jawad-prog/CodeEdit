# 05 — UI and Navigation

Status: VERIFIED from source structure. Visual behavior not executed (no macOS host in this environment).

## Root window structure

A workspace window is an AppKit window owned by `CodeEditWindowController`, whose
`contentViewController` is a `CodeEditSplitViewController` (an `NSSplitViewController`).
There are three split items:

1. **Navigator** (`NavigatorAreaView`) — sidebar.
2. **Main content** (`WorkspaceView`) — editor area, utility area and status bar.
3. **Inspector** (`InspectorAreaView`) — trailing sidebar.

```mermaid
flowchart TD
    W[NSWindow] --> WC[CodeEditWindowController]
    WC --> SV[CodeEditSplitViewController NSSplitViewController]
    SV --> NAV[Navigator split item: NavigatorAreaView]
    SV --> MAIN[Main split item: NSHostingController of WorkspaceView]
    SV --> INSP[Inspector split item: InspectorAreaView]
    NAV --> NT[NavigatorTab: project, source control, search, extension tabs]
    MAIN --> EA[EditorLayoutView]
    MAIN --> UA[UtilityAreaView overlay]
    MAIN --> SB[StatusBarView]
    MAIN --> NP[NotificationPanelView overlay]
    EA --> EAV[EditorAreaView per Editor]
    EAV --> EAFV[EditorAreaFileView]
    EAFV --> CFV[CodeFileView -> SourceEditor]
    EAFV --> NTV[NonTextFileView / QuickLook / PDF / image]
    INSP --> IT[InspectorTab: file, git history, internal dev, extension tabs]
```

Toolbar is an `NSToolbar` owned by `CodeEditWindowController`
(`CodeEditWindowController+Toolbar.swift`). It is not a SwiftUI toolbar for the workspace window.

## Main editor column

`WorkspaceView` (`CodeEdit/WorkspaceView.swift`) is the SwiftUI root inside the main split item.

- It requires a `workspaceFileManager` and `sourceControlManager` before rendering.
- It lays out a vertical `SplitView` with the editor area and a utility-area placeholder.
- `UtilityAreaView` and `StatusBarView` are overlaid and offset by measured heights, rather than
  being a separate split item. `utilityAreaViewModel.isMaximized` changes the layout.
- `NotificationPanelView` is overlaid at top-trailing.
- It listens for theme/appearance changes and refreshes source-control remotes/stashes.
- It saves the window frame to workspace state on `NSWindow.willCloseNotification`.
- Dropping file URLs opens them in the active editor (`handleDrop`).

### Editor area and tabs

- `EditorManager` owns an `EditorLayout` tree (`one`, `horizontal(SplitViewData)`,
  `vertical(SplitViewData)`).
- `SplitViewData` is an `ObservableObject` holding `[EditorLayout]` and an axis. It supports
  splitting, closing and flattening.
- Each `Editor` is an `ObservableObject` holding an `OrderedSet<EditorInstance>` of tabs, tab
  history (`Deque<CEWorkspaceFile>`), a selected tab, and a temporary tab.
- `EditorInstance` is one tab: file reference, cursor positions, scroll position, find/replace
  text, a `RangeTranslator` coordinator, and Combine subscriptions for state restoration.
- `EditorAreaView` renders the selected tab, the editor tab bar (`EditorTabBarView`) and jump bar
  (`EditorJumpBarView`), and handles file drops.
- `EditorLayoutView` recursively renders split groups using the custom `SplitView` component.

Tab closure, history navigation and temporary ("preview") tabs are implemented in
`Editor.swift`, `Editor+History.swift` and `Editor+TabSwitch.swift`.

## Navigator

`NavigatorAreaView` builds its tab list from `NavigatorTab`:

- `.project` → `ProjectNavigatorView` (AppKit `NSOutlineView` wrapped in SwiftUI)
- `.sourceControl` → `SourceControlNavigatorView` (Changes / History / Repository segmented UI)
- `.search` → `FindNavigatorView`
- extension-provided navigator scenes

`NavigatorAreaViewModel` holds `selectedTab` and `tabItems`. The panel chrome is
`WorkspacePanelView`, which places the tab bar at top, side or trailing edge depending on settings
and macOS version.

The project navigator is a hand-written AppKit view controller:
`ProjectNavigatorViewController` owns an `NSScrollView`, a `ProjectNavigatorNSOutlineView`,
and an `NSMenu` (`ProjectNavigatorMenu`). Data source and delegate behavior are split across
extensions (`+NSOutlineViewDataSource`, `+NSOutlineViewDelegate`, `+NSMenuDelegate`,
`+OutlineTableViewCellDelegate`). File operations live in `ProjectNavigatorMenuActions.swift`
and `CEWorkspaceFileManager+FileManagement.swift`.

## Inspector

`InspectorAreaView` mirrors the navigator pattern with `InspectorTab`:

- `.file` → `FileInspectorView`
- `.gitHistory` → `HistoryInspectorView`
- `.internalDevelopment` → developer-only view, gated by a setting
- extension-provided inspector scenes

It uses the same `WorkspacePanelView`, with the tab bar trailing and grouped form style.

## Utility area and status bar

- `UtilityAreaViewModel` owns `selectedTab` (`UtilityAreaTab`: terminal, debug console, output),
  the terminal list, selection, collapse/maximize state, height and tab view model.
- `StatusBarView` is the bottom bar. It has utility tabs on the left, file info and cursor
  position on the right, and a drag gesture that resizes the drawer through `SplitViewProxy`.
- `StatusBarView.height` is 37 on macOS 26 and 29 before it.
- Terminal panes are hosted by `UtilityAreaTerminalView`; terminal state is cached in
  `TerminalCache` so switching tabs does not kill shells.

## Overlays, panels and sheets

| UI | Presentation | Owner |
|---|---|---|
| Quick Open | `SearchPanel` child window (`NSWindow.addChildWindow`) | `CodeEditWindowController.openQuickly` |
| Command palette | `SearchPanel` child window | `CodeEditWindowController.openCommandPalette` |
| Git push/pull/fetch/stash/remote/switch | SwiftUI `.sheet` and `.alert` | `WorkspaceSheets.swift` |
| Workspace settings | `NSWindow` sheet | `CodeEditWindowControllerExtensions.openWorkspaceSettings` |
| In-app notifications | Overlay panel | `NotificationPanelView` |
| Activity viewer | Toolbar-hosted SwiftUI view | `ActivityViewer` |
| Settings | Separate SwiftUI `Window` scene | `SettingsWindow` |
| Welcome | Separate `WelcomeWindow` scene | `WelcomeWindow` package |
| About | Separate `AboutWindow` scene | `AboutWindow` package |
| Extensions | Separate SwiftUI `Window` scene | `ExtensionManagerWindow` |

## AppKit ↔ SwiftUI interoperability

| Mechanism | Examples |
|---|---|
| `NSHostingController` as split items | navigator, main workspace, inspector |
| `NSHostingView` for toolbar items | branch picker, task buttons, activity viewer, notifications |
| `NSHostingView` for sheets/panels | workspace settings, quick open, command palette |
| `NSViewRepresentable` | `TerminalEmulatorView`, `AnyFileView` (QuickLook) |
| `NSViewControllerRepresentable` | `SourceEditor`, `ExtensionSceneView` |
| `NSViewController` wrapped in SwiftUI | `ProjectNavigatorView` hosts `ProjectNavigatorViewController` |
| AppKit delegates | `NSToolbarDelegate`, `NSWindowDelegate`, `NSOutlineViewDataSource/Delegate`, `NSMenuDelegate`, `NSDocumentController` subclass |
| Method swizzling | `NSMenuItem.keyEquivalentModifierMask` setter, `NSSplitViewItem.canCollapse` getter |
| AppKit dialogs | `NSOpenPanel`, `NSSavePanel`, `NSAlert` |

`CodeEditWindowController` intentionally moved from a full SwiftUI root window to an
`NSSplitViewController` root because SwiftUI layout did not cooperate with AppKit's
inspector/navigator toolbar and split behavior (comment in `CodeEditWindowController.swift`
lines 52-65).

## Menu and command system

- `CodeEditCommands` groups `MainCommands`, `FileCommands`, `ViewCommands`, `FindCommands`,
  `NavigateCommands`, `TasksCommands`, optional `SourceControlCommands`, `EditorCommands`,
  `ExtensionCommands`, `WindowCommands`, and `HelpCommands`.
- `CommandManager` registers command-palette actions, sometimes from window controllers
  (`CodeEditWindowControllerExtensions.registerCommands`).
- `KeybindingManager` loads `default_keybindings.json` from the app bundle into a dictionary of
  `KeyboardShortcutWrapper` values.
- `ModifierKeysObserver` tracks modifier state for alternate menu items.
- `NSMenuItem` swizzling maps `.numericPad` to `isAlternate`, rebuilds the Open Recent submenu,
  and hides SwiftUI's generated `OpenWindowAction` menu items.

## Settings UI

`SettingsView` is a `NavigationSplitView` with a sidebar of `PageAndSettings` and detail pages.
Pages are declared statically in `SettingsView.pages` (General, Accounts, Navigation, Theme,
Text Editing, Terminal, Search, Source Control, Locations, Language Servers, Developer).
`SettingsWindow` is a SwiftUI `Window` scene with fixed width 715 and content-size
resizability.

## Window management details

- `WindowObserver`/`WindowBox` publishes the hosting `NSWindow` into the SwiftUI environment.
- `CodeEditWindowController` observes split-item collapse state with KVO and stores it in
  workspace state.
- Spring-loaded sidebar behavior plus haptic feedback is implemented in
  `CodeEditSplitViewController.splitView(_:constrainSplitPosition:ofSubviewAt:)`.
- Window title is hidden when the toolbar is shown and set to the folder name when the toolbar
  is collapsed.
