# ARCHITECTURE

Condensed architecture of CodeEdit at `fa2aebd8`.

## System context

```mermaid
flowchart LR
    User[Developer] --> CE[CodeEdit.app]
    CE --> FS[Local filesystem / workspace]
    CE --> Git[git executable via zsh]
    CE --> LSP[Language server processes]
    CE --> Shell[User shell: bash/zsh]
    CE --> API[GitHub / GitLab / Bitbucket APIs]
    CE --> Sparkle[Sparkle appcast]
    CE --> Reg[Mason language-server registry]
    Finder[Finder Sync extension] --> CE
    Ext[ExtensionKit extensions] <--> CE
```

CodeEdit is a desktop developer tool that composes macOS APIs, external CodeEdit frameworks and
child processes. It is not a server or a cross-platform app.

## Containers / targets

```mermaid
flowchart TB
    subgraph App[CodeEdit.app - sandboxed macOS app]
        SwiftUI[SwiftUI scenes and views]
        AppKit[AppKit document, window, toolbar shell]
        Services[Workspace services: editors, files, git, tasks, LSP]
        ExtHost[Extension host views]
    end
    subgraph Ext[OpenWithCodeEdit.appex]
        FinderSync[Finder Sync]
    end
    subgraph Deps[SwiftPM dependencies]
        Editor[CodeEditSourceEditor + CodeEditTextView]
        LSPStack[LanguageClient + LanguageServerProtocol + JSONRPC]
        Term[SwiftTerm fork]
        Kit[CodeEditKit]
        DB[GRDB]
        Update[Sparkle]
        Aux[WelcomeWindow, AboutWindow, Symbols, Languages, LogStream]
    end
    SwiftUI --> Services
    AppKit --> Services
    AppKit --> SwiftUI
    Services --> Editor
    Services --> LSPStack
    Services --> Term
    ExtHost --> Kit
    Services --> DB
    SwiftUI --> Update
    FinderSync --> App
```

## Layering

```
┌──────────────────────────────────────────────────────────────┐
│ macOS shell: NSApplication, NSDocument, NSWindow, NSToolbar,  │
│ NSSplitView, menus, panels, app extensions                    │
├──────────────────────────────────────────────────────────────┤
│ SwiftUI feature layer: WorkspaceView, Navigator, Inspector,   │
│ UtilityArea, Settings, ExtensionManager, sheets, overlays     │
├──────────────────────────────────────────────────────────────┤
│ Workspace service/model layer: WorkspaceDocument, EditorManager│
│ CEWorkspaceFileManager, SourceControlManager, TaskManager,    │
│ LSPService, RegistryManager, NotificationManager, ThemeModel  │
├──────────────────────────────────────────────────────────────┤
│ External engine layer: CodeEditSourceEditor, CodeEditTextView,│
│ CodeEditLanguages, LanguageClient/LSP/JSONRPC, SwiftTerm,     │
│ CodeEditKit, GRDB, Sparkle                                   │
├──────────────────────────────────────────────────────────────┤
│ OS facilities: FSEvents, Keychain, Search Kit, PTY, XPC,      │
│ app groups, UserDefaults, SQLite, QuickLook, PDFKit, AVKit    │
└──────────────────────────────────────────────────────────────┘
```

## Key design decisions

1. **NSDocument as the workspace abstraction.**
   A folder is a document (`WorkspaceDocument`), and each text file is another document
   (`CodeFileDocument`). This buys AppKit's open/save/close/restoration machinery, but it also
   means the app inherits NSDocument's quirks and must manually track edited state.

2. **AppKit shell, SwiftUI contents.**
   The workspace window is an `NSSplitViewController` hosting SwiftUI views. SwiftUI alone was
   rejected for the split/inspector/toolbar behavior (source comment in
   `CodeEditWindowController.swift`).

3. **Editor as external frameworks.**
   The app integrates `CodeEditSourceEditor` and `CodeEditTextView` rather than implementing
   text editing. This concentrates editor complexity in separately versioned packages.

4. **Process-based extensibility.**
   Git, terminals, tasks and language servers are separate processes. There is no embedded Git
   engine and no in-process terminal. This matches the platform but makes lifecycle, sandboxing
   and output parsing the app's responsibility.

5. **Global settings singleton plus environment injection.**
   `Settings.shared` is read directly by `@AppSettings`, while `SettingsInjector` also places the
   settings value in the SwiftUI environment. There is no single reactive source per setting.

6. **Per-workspace composed object graph.**
   `WorkspaceDocument.initWorkspaceState` constructs nearly every per-project service in one
   place, which makes the workspace the de-facto composition root.

7. **Extension model via ExtensionKit.**
   Extensions are separate processes discovered through a custom extension point and hosted
   over XPC, with UI embedded through `EXHostViewController`.

## Runtime topology

```mermaid
flowchart TD
    Main[CodeEdit process]
    Main --> GitProc[zsh -> git]
    Main --> TermProc[zsh/bash PTY per terminal]
    Main --> TaskProc[zsh -lic per task]
    Main --> LSPProc[language server process per language+workspace]
    Main --> FinderExt[Finder Sync extension process]
    Main --> ExtProcs[ExtensionKit extension processes]
    Main --> SQLite[(SQLite files)]
    Main --> Defaults[(UserDefaults)]
    Main --> Keychain[(Keychain)]
```

Each language server is keyed by `(languageId, workspacePath)`. Each terminal has a UUID. Tasks
are keyed by task UUID and run instance.

## Cross-cutting state ownership

| State | Owner |
|---|---|
| App preferences | `Settings.shared` |
| Workspace tree and Git decorations | `CEWorkspaceFileManager` + `SourceControlManager` |
| Open editors/tabs | `EditorManager` |
| Per-file undo | `UndoManagerRegistration` |
| Cursor/scroll persistence | `EditorStateRestoration` |
| Terminal processes | `TerminalCache` + `UtilityAreaViewModel` |
| Running tasks | `TaskManager` |
| Language server processes | `LSPService` |
| Installed extensions | `ExtensionManager`/`ExtensionDiscovery` |
| Window/panel geometry | `CodeEditWindowController` + workspace state in `UserDefaults` |

## Quality attributes

- **Native feel**: full AppKit window/toolbar/split behavior, native text input, system menus.
- **Extensibility**: language servers, terminal shells, ExtensionKit UI extensions.
- **Performance**: custom line-based text view, visible-range highlighting, async tree-sitter
  parsing, chunked LSP updates.
- **Security**: sandbox + hardened runtime, but executes user code by design and has shell-string
  construction risks.
- **Testability**: meaningful unit tests around models and indexing; weak around lifecycle, UI,
  settings and Git.

## Related documents

`04-architecture-and-module-boundaries.md`, `MODULE-DEPENDENCIES.md`,
`CRITICAL-WORKFLOWS.md`, `20-known-issues-and-technical-debt.md`.
