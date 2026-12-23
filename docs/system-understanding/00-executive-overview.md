# 00 — Executive Overview

Status: VERIFIED unless marked otherwise.

## What this codebase is

CodeEdit is a native macOS code editor written in Swift, SwiftUI and AppKit. It is an
NSDocument-based application: a workspace is an `NSDocument` representing a folder, and each
open text file is another `NSDocument` owned by the process. The window shell is AppKit
(`NSWindowController`, `NSSplitViewController`, `NSToolbar`) and the pane contents are SwiftUI.

Repository investigated: `/home/jawad/Desktop/Projects/CodeEdit`
- Branch `main`, HEAD `fa2aebd8` ("macOS Tahoe Navigator, Inspector, and Utility Area (#2126)").
- 874 tracked files, 2,186 commits in history.
- App version `0.3.6`, build `47` (`CodeEdit/Info.plist`).
- No local modifications. No fork-specific commits. See `01-repository-and-fork-analysis.md`.

## Primary technologies

| Technology | Evidence |
|---|---|
| Swift 5 language mode | `SWIFT_VERSION = 5.0`, `CodeEdit.xcodeproj/project.pbxproj` |
| SwiftUI | 343 `import SwiftUI` occurrences |
| AppKit / Cocoa | `CodeEditWindowController`, `CodeEditSplitViewController`, `NSToolbar`, `NSDocument` |
| Xcode project | `CodeEdit.xcodeproj/project.pbxproj` |
| Swift Package Manager via Xcode | `CodeEdit.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` |
| macOS 14 deployment target | `MACOSX_DEPLOYMENT_TARGET = 14.0` |

The main external frameworks that carry real responsibility are:

- `CodeEditSourceEditor` + `CodeEditTextView` — the editor engine.
- `CodeEditLanguages` + `TreeSitter`/`SwiftTreeSitter` — syntax highlighting grammars.
- `LanguageClient`, `LanguageServerProtocol`, `JSONRPC` — LSP transport and types.
- `SwiftTerm` (CodeEdit fork, branch `codeedit`) — terminal emulator.
- `CodeEditKit` + `ExtensionKit`/`ExtensionFoundation` — extension model and XPC hosting.
- `GRDB`/SQLite — editor state restoration and LaunchServices extension-election database access.
- `Sparkle` — updates.
- `WelcomeWindow`, `AboutWindow` — auxiliary scenes.

`Git` operations are not a library: they are shell commands run through `ShellClient`.

## Architecture in one picture

```mermaid
flowchart TD
    A[CodeEditApp SwiftUI @main] --> B[AppDelegate]
    A --> C[SwiftUI scenes: Welcome, Extensions, About, Settings]
    B --> D[CodeEditDocumentController NSDocumentController]
    D --> E[WorkspaceDocument folder]
    D --> F[CodeFileDocument text file]
    E --> G[CEWorkspaceFileManager FSEvents + file tree]
    E --> H[EditorManager EditorLayout / Editor / EditorInstance]
    E --> I[SourceControlManager -> GitClient -> ShellClient -> /bin/zsh -> git]
    E --> J[TaskManager -> CEActiveTask -> SwiftTerm PTY]
    E --> K[CEWorkspaceSettings .codeedit/settings.json]
    H --> L[WorkspaceView]
    L --> M[CodeEditWindowController]
    M --> N[CodeEditSplitViewController]
    N --> O[NavigatorAreaView]
    N --> P[WorkspaceView editor area]
    N --> Q[InspectorAreaView]
    P --> R[CodeFileView]
    R --> S[SourceEditor from CodeEditSourceEditor]
    S --> T[TextViewController]
    T --> U[TextView from CodeEditTextView]
    T --> V[TreeSitterClient highlighter]
    F --> W[CodeFileDocument NSTextStorage]
    W --> S
    W --> X[LSPService -> LanguageServer -> LanguageClient/JSONRPC -> LSP process]
    X --> Y[SemanticTokenHighlightProvider]
    Y --> T
```

## Subsystem summary

| Subsystem | Owner in this repo | External implementation |
|---|---|---|
| App lifecycle and document model | `CodeEditApp.swift`, `AppDelegate.swift`, `CodeEditDocumentController.swift`, `WorkspaceDocument.swift` | AppKit `NSDocument` |
| Workspace/file tree | `Features/CEWorkspace` | FSEvents API |
| Editor UI and tab/split management | `Features/Editor`, `Features/SplitView` | `CodeEditSourceEditor`, `CodeEditTextView` |
| Text editing engine | integration in `CodeFileView.swift`, `CodeFileDocument.swift`, `EditorInstance.swift` | `CodeEditSourceEditor`, `CodeEditTextView` |
| Syntax highlighting | `CodeFileView.swift` provider list, semantic tokens in `Features/LSP/Features/SemanticTokens` | tree-sitter via `CodeEditLanguages`/`CodeEditSourceEditor` |
| Language servers | `Features/LSP` | `LanguageClient`, `LanguageServerProtocol`, `JSONRPC` |
| Terminal | `Features/TerminalEmulator` | `SwiftTerm` fork |
| Task running | `Features/Tasks` | SwiftTerm PTY + `/bin/zsh -lic` |
| Source control | `Features/SourceControl` | `/bin/zsh -lic` + `git` |
| Settings | `Features/Settings` | JSON file + UserDefaults |
| Extensions | `Features/Extensions` | `CodeEditKit`, `ExtensionKit`, `ExtensionFoundation` |
| Finder integration | `OpenWithCodeEdit/FinderSync.swift` | `FinderSync` app extension |
| Search index | `Features/Documents/Indexer` | macOS Search Kit (`SKIndex`) |
| Persistence | settings JSON, `.codeedit/settings.json`, UserDefaults, SQLite, Keychain | GRDB, Security framework |

## Highest-value findings

1. The editor is not `TextEditor`. It is `SourceEditor` from `CodeEditSourceEditor`, which wraps
   `TextViewController` and the custom `TextView` from `CodeEditTextView`. Rendering, layout,
   selections, undo and highlighting are owned by those packages.
2. LSP is only partially surfaced in the product UI. `LanguageServer` has request methods for
   completion, hover, definition, references, rename, formatting, diagnostics, folding and more
   (`Features/LSP/LanguageServer/Capabilities`), but only semantic-token highlighting is wired
   into the editor UI (`SemanticTokenHighlightProvider.swift`). Event handling has TODO/empty
   branches (`LSPService+Events.swift`).
3. Installed language servers from the registry are recorded in settings, but `LSPService`
   builds its binary map only from `developerSettings.lspBinaries`
   (`LSPService.swift` lines 124-140). The registry and the running LSP service are not
   connected in the inspected code. This is a real integration gap.
4. Git is executed through a login interactive `/bin/zsh -lic` shell (`ShellClient.swift`),
   not through libgit2. The same shell mechanism runs workspace tasks, but tasks use a
   SwiftTerm PTY (`CEActiveTaskTerminalView.swift`).
5. There are three persistence mechanisms with different scopes: global settings JSON,
   per-workspace `.codeedit/settings.json`, and `UserDefaults` keyed by workspace URL for window
   state. Editor cursor/scroll state uses a GRDB SQLite database.
6. The app is sandboxed with user-selected read/write access, app groups, and network client
   entitlement (`CodeEdit/CodeEdit.entitlements`). Shell execution is therefore constrained by
   the sandbox, yet the product deliberately runs user-shell commands.
7. The repository is at upstream `main` exactly. There is no fork customization to preserve.

## How to use this documentation

Start at `MASTER-INDEX.md`, then read `ARCHITECTURE.md` and `MODULE-DEPENDENCIES.md`. For a
specific change, read the matching numbered document and `CRITICAL-WORKFLOWS.md`. Each finding
carries a path and, where possible, a type or function name.
