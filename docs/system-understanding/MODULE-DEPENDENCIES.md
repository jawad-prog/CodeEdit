# MODULE DEPENDENCIES

Status: derived from `import` statements and type usage. No compiler-enforced module boundaries exist inside the app target.

## Internal subsystem graph

```mermaid
flowchart TD
    App[CodeEditApp]
    Del[AppDelegate]
    DC[CodeEditDocumentController]
    WD[WorkspaceDocument]
    WC[CodeEditWindowController]
    SV[CodeEditSplitViewController]
    NAV[NavigatorArea]
    INS[InspectorArea]
    WV[WorkspaceView]
    EA[EditorArea / EditorLayout]
    EM[EditorManager]
    ED[Editor]
    EI[EditorInstance]
    CF[CodeFileDocument]
    WFM[CEWorkspaceFileManager]
    WF[CEWorkspaceFile]
    SCM[SourceControlManager]
    GC[GitClient]
    SHC[ShellClient]
    TM[TaskManager]
    AT[CEActiveTask]
    TERM[TerminalEmulator / UtilityArea]
    LSP[LSPService]
    SRV[LanguageServer]
    REG[RegistryManager]
    SET[Settings]
    TH[ThemeModel]
    EXM[ExtensionManager]
    EXD[ExtensionDiscovery]
    NM[NotificationManager]
    SR[SearchState / SearchIndexer]
    UR[UndoManagerRegistration]
    ESR[EditorStateRestoration]

    App --> Del
    App --> SET
    App --> DC
    DC --> WD
    DC --> LSP
    WD --> WC
    WD --> WFM
    WD --> EM
    WD --> SCM
    WD --> TM
    WD --> SET
    WD --> SR
    WD --> UR
    WD --> EXM
    WC --> SV
    SV --> NAV
    SV --> WV
    SV --> INS
    WV --> EA
    EA --> EM
    EM --> ED
    ED --> EI
    EI --> WF
    WF --> CF
    CF --> ESR
    WFM --> WF
    WFM --> SCM
    SCM --> GC
    GC --> SHC
    TM --> AT
    AT --> TERM
    TERM --> SET
    LSP --> SRV
    LSP --> SET
    REG --> SET
    EXM --> EXD
    TH --> SET
    NM --> WV
```

## Internal dependency rules

1. `WorkspaceDocument` depends on almost every per-workspace service. It is the hub and the main coupling point.
2. `CodeFileDocument` depends on the editor packages and the LSP document objects; it is the shared state between the editor UI and the LSP client.
3. `EditorManager` → `Editor` → `EditorInstance` → `CEWorkspaceFile` → `CodeFileDocument` is the editor ownership chain.
4. `SourceControlManager` → `GitClient` → `ShellClient` is the Git chain; `CEWorkspaceFileManager` depends on `SourceControlManager` and vice versa (weak reference back).
5. `TaskManager` → `CEActiveTask` → `CEActiveTaskTerminalView` → SwiftTerm is the task chain.
6. `LSPService` → `LanguageServer` → `InitializingServer`/`JSONRPCServerConnection` is the LSP chain.
7. SwiftUI views read models through `EnvironmentObject`; they rarely own business logic.
8. Settings are global and reachable from nearly every subsystem through `Settings.shared`/`@AppSettings`.

## External package matrix

| Package | App modules that import it | Depends on | Criticality |
|---|---|---|---|
| CodeEditSourceEditor | Editor views, LSP semantic tokens, Theme, status bar, restoration, CodeFileDocument | CodeEditTextView, CodeEditLanguages, CodeEditSymbols, TextFormation | Critical |
| CodeEditTextView | LSP coordinators, editor views, undo, CodeFileDocument, range extensions | TextStory, swift-collections | Critical |
| CodeEditLanguages | LSP, CodeFileDocument, CodeFileView, FileInspector, language mapping | SwiftTreeSitter, tree-sitter | High |
| CodeEditSymbols | Status bar, contributor row, jump bar, Git history/repo views, branch picker, feature icon, AppDelegate | none | Low |
| LanguageClient | LanguageServer, LSPService, events, semantic map, tests | JSONRPC, LanguageServerProtocol, ProcessEnv, Queue, Rearrange | Critical |
| LanguageServerProtocol | 44 app files across LSP and documents | none (types) | Critical |
| JSONRPC | LanguageServer, LSPService, tests | none directly | High |
| SwiftTerm | Terminal views, task views, cache, color helpers | none in app | Critical |
| CodeEditKit | Extensions, tabs, commands | ExtensionKit, ExtensionFoundation, ConcurrencyPlus | High (extensions) |
| GRDB | EditorStateRestoration, ExtensionDiscovery | Semaphore | Medium |
| Sparkle | SoftwareUpdater, MainCommands | none | Medium |
| WelcomeWindow | App scenes, welcome buttons, recent projects, document controller | app-defined | Medium |
| AboutWindow | App scenes, about views | app-defined | Low |
| LogStream | Utility output sources/views | none | Low |
| CollectionConcurrencyKit | OpenQuickly, ExtensionDiscovery, fuzzy search | none | Low |
| swift-collections | Editor, EditorManager, restoration | none | Medium |
| swift-async-algorithms | LSPContentCoordinator | none | Medium |
| SwiftUI-Introspect | Settings views | none | Low |
| ZIPFoundation | RegistryManager | none | Low |
| SnapshotTesting | CodeEditTests | none | Test |
| SwiftLintPlugin | Build plugin | SwiftLint | Build |

## Direction rules worth preserving

- Feature views should not spawn processes directly; process work lives in services/managers.
- Editor packages own text mechanics; app code should not duplicate them.
- `WorkspaceDocument` should stay a composition root, not accumulate feature logic, but currently does both.
- LSP capabilities are separate from UI; new UI features should consume the capability methods rather than reimplement protocol calls.
- Git command construction should move away from shell strings (see `16-security-and-entitlements.md`).

## Cyclic dependencies observed

- `CEWorkspaceFileManager` ↔ `SourceControlManager`: the manager holds a weak source-control reference, and the source-control manager holds a weak file-manager reference. Both are set in `WorkspaceDocument.initWorkspaceState`.
- `WorkspaceDocument` ↔ `EditorManager`: the editor manager holds a weak workspace, and the workspace holds the manager.
- `Settings` is a singleton reached from models, so it is a global dependency, not an injected one, despite the environment wrapper.

## Package version coupling

The editor and LSP stacks are separately versioned but tightly coupled at the type level:

- `CodeFileDocument` implements `LanguageServerDocument` and exposes `NSTextStorage`, tying the LSP layer to CodeEditTextView's storage type.
- `SemanticTokenHighlightProvider` conforms to CodeEditSourceEditor's `HighlightProviding` while consuming LanguageServerProtocol types.
- Updating any one of CodeEditSourceEditor, CodeEditTextView, LanguageClient or LanguageServerProtocol can require changes in the app and in the others.
