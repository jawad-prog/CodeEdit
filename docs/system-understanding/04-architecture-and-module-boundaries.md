# 04 — Architecture and Module Boundaries

Status: VERIFIED for file ownership; INFERRED for intended layering (there are no enforced module boundaries).

## Target boundaries

The Xcode project has four native targets (`CodeEdit.xcodeproj/project.pbxproj`):

| Target | Product | Role |
|---|---|---|
| `CodeEdit` | `CodeEdit.app` | Main application |
| `OpenWithCodeEdit` | `OpenWithCodeEdit.appex` | Finder Sync extension embedded in the app |
| `CodeEditTests` | `CodeEditTests.xctest` | Unit/integration tests |
| `CodeEditUITests` | `CodeEditUITests.xctest` | UI tests |

There is no separate framework target for `CodeEditUI` in this checkout. `CodeEditUI/` contains
one Swift file, and the reusable components are inside the app target under
`CodeEdit/Features/CodeEditUI/`. The app is therefore a single Swift module plus an app
extension and two test bundles.

## Layering as implemented

```mermaid
flowchart TB
    subgraph Shell[AppKit shell]
        NSDoc[NSDocument / NSDocumentController]
        NSWin[NSWindowController / NSSplitViewController / NSToolbar]
        NSAppDelegate[AppDelegate]
    end
    subgraph SwiftUI[SwiftUI feature layer]
        WV[WorkspaceView]
        NAV[NavigatorAreaView]
        INS[InspectorAreaView]
        UTIL[UtilityAreaView]
        EDITORUI[EditorLayoutView / EditorAreaView / CodeFileView]
        SETTINGS[SettingsView]
        EXTUI[ExtensionManagerWindow]
    end
    subgraph Services[Service / model layer]
        EM[EditorManager]
        WM[CEWorkspaceFileManager]
        SCM[SourceControlManager]
        TM[TaskManager]
        LSP[LSPService]
        REG[RegistryManager]
        NM[NotificationManager]
        EXM[ExtensionManager]
        THEME[ThemeModel]
        SET[Settings]
    end
    subgraph Engine[External engines]
        CESE[CodeEditSourceEditor]
        CETV[CodeEditTextView]
        CEL[CodeEditLanguages]
        LC[LanguageClient / LSP / JSONRPC]
        ST[SwiftTerm]
        GRDB[GRDB]
        SPK[Sparkle]
        WW[WelcomeWindow / AboutWindow]
    end
    NSAppDelegate --> NSDoc
    NSDoc --> NSWin
    NSWin --> WV
    WV --> NAV
    WV --> EDITORUI
    WV --> UTIL
    NSWin --> INS
    WV --> EM
    EM --> CESE
    EDITORUI --> CESE
    CESE --> CETV
    CESE --> CEL
    WM --> SCM
    SCM --> ShellGit[ShellClient -> zsh -> git]
    TM --> ST
    EDITORUI --> LSP
    LSP --> LC
    SET --> SETTINGS
    THEME --> SETTINGS
    EXM --> EXTUI
```

## Ownership matrix

| Concern | Main app owns | External framework owns |
|---|---|---|
| Workspace as document | `WorkspaceDocument` lifecycle, restoration keys, split view shell | `NSDocument` base behavior |
| File tree | Caching, FSEvents handling, file operations, Git status decoration | FSEvents API |
| Text buffer | Holds `NSTextStorage`, file encoding, save/read | `CodeEditTextView` consumes storage |
| Text input, selection, layout | Integration and configuration | `CodeEditTextView` (`TextView`, `TextLayoutManager`, `TextSelectionManager`) |
| Editor controller | Wires providers/coordinators/undo | `CodeEditSourceEditor` (`SourceEditor`, `TextViewController`, `Highlighter`, `TreeSitterClient`) |
| Syntax highlighting | Chooses providers, maps LSP tokens | tree-sitter queries and grammar in `CodeEditLanguages`/`CodeEditSourceEditor` |
| LSP process | Spawns, configures, tracks servers, document sync | `LanguageClient` process/data channel, `LanguageServerProtocol` types, `JSONRPC` framing |
| Terminal | Chooses shell, injects env, caches views, themes | `SwiftTerm` PTY/terminal emulation |
| Tasks | Model, status, signals, notifications | SwiftTerm `LocalProcess` |
| Git | Command construction, status parsing, UI, account models | `git` executable through zsh |
| Settings | Schema, JSON persistence, environment injection | none |
| Extensions | Discovery, host views, XPC environment | `ExtensionKit`/`ExtensionFoundation`, `CodeEditKit` protocol |

## Dependency rules observed in code

1. Feature SwiftUI views read models from `EnvironmentObject`
   (`WorkspaceDocument`, `EditorManager`, `UtilityAreaViewModel`, `StatusBarViewModel`,
   `TaskManager`, `UndoManagerRegistration`, `SourceControlManager`). This is the main
   cross-feature wiring mechanism. See `CodeEditSplitViewController.viewDidLoad`.
2. Feature code imports the external engine directly. There is no anti-corruption layer around
   `CodeEditSourceEditor`, `CodeEditTextView`, `SwiftTerm`, `GRDB` or `LanguageServerProtocol`.
3. Global singletons are common: `Settings.shared`, `ThemeModel.shared`, `ExtensionManager.shared`,
   `ExtensionDiscovery.shared`, `RegistryManager.shared`, `NotificationManager.shared`,
   `KeybindingManager.shared`, `EditorStateRestoration.shared`, `CodeEditDocumentController.shared`.
4. `ServiceContainer` is a small static registry with three lifetimes (`.singleton`,
   `.newSingleton`, `.new`) (`Utils/DependencyInjection/ServiceContainer.swift`). Only `LSPService`
   is registered at launch, and it is resolved by `@Service` in `CodeEditDocumentController` and
   `@LazyService` in `AppDelegate`.
5. `World` is a second, minimal composition root for `ShellClient`
   (`World.swift`, `currentWorld.shellClient`). `SourceControlManager` reads from it.
6. There is no package-level modularization inside the app target. Boundaries are directory
   conventions, not compiler-enforced ones.
7. `CodeEditDocumentController` is both the `NSDocumentController` subclass and a de-facto
   coordinator between documents, LSP workspace shutdown and scene opening.

## Architectural consequences

- Any change to `EditorManager`, `WorkspaceDocument` or `CEWorkspaceFile` has broad blast radius
  because many SwiftUI views observe them.
- External editor behavior is controlled by `SourceEditorConfiguration` in
  `CodeFileView.swift`; changing that one file changes most editing behavior.
- Because settings are injected through the environment and `@AppSettings` also reads the
  singleton directly, views can observe settings without a single source of truth per setting.
- The LSP service is a singleton shared by all workspaces; clients are keyed by
  `(languageId, workspacePath)`.

## Where to add new features

| Feature type | Existing pattern to follow |
|---|---|
| New navigator tab | `NavigatorTab` enum + `NavigatorAreaView` tab list |
| New inspector tab | `InspectorTab` enum + `InspectorAreaView` |
| New utility-area tab | `UtilityAreaTab` enum |
| New editor file type | `EditorAreaFileView` / `NonTextFileView` dispatch |
| New LSP capability UI | Add request method under `LanguageServer/Capabilities`, then wire it into an editor/UI service; currently semantic tokens are the only wired example |
| New setting | Extend `SettingsData` sub-struct, add to its `searchKeys`, add view under `Settings/Pages` |
| New workspace setting | Extend `CEWorkspaceSettingsData` and its `CodingKeys` |
| New extension surface | `CodeEditKit` `ExtensionKind` + a host enum case (navigator/inspector/settings) |

No architecture was changed during this investigation.
