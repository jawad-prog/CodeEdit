# 21 — Glossary and Domain Model

Status: definitions derived from the implementation.

## Core terms

| Term | Meaning in CodeEdit | Type / file |
|---|---|---|
| Workspace | An open project folder. | `WorkspaceDocument` |
| Workspace document | `NSDocument` representing a folder; owns most per-project services. | `Features/Documents/WorkspaceDocument/WorkspaceDocument.swift` |
| Code file document | `NSDocument` representing one text file's content, encoding and change state. | `Features/Documents/CodeFileDocument/CodeFileDocument.swift` |
| Document controller | Process-wide `NSDocumentController` subclass; routes opens, new documents and removal. | `CodeEditDocumentController` |
| Workspace file | A cached node (file, folder or symlink) in the workspace tree. | `CEWorkspaceFile` |
| Workspace file manager | Lazy file-tree cache plus filesystem event handling. | `CEWorkspaceFileManager` |
| Editor | One tab group in a split layout; owns tabs and history. | `Editor` |
| Editor instance / tab | One open file within a tab group, with cursor/scroll/find state. | `EditorInstance` |
| Editor layout | Recursive tree of editor groups and split containers. | `EditorLayout` |
| Split view data | Children and axis of a split editor container. | `SplitViewData` |
| Editor manager | Owns the layout, active editor and flattened-editor cache. | `EditorManager` |
| Temporary tab | Preview tab replaced when another file is previewed. | `Editor.temporaryTab` |
| History | Back/forward list of visited files. | `Editor.history`, `Editor+History.swift` |

## UI terms

| Term | Meaning |
|---|---|
| Navigator | Leading sidebar: project tree, source control, search, extension tabs. |
| Inspector | Trailing sidebar: file info, Git history, internal development, extension tabs. |
| Utility area | Bottom drawer: terminal, debug console, output. |
| Status bar | Bar above the utility drawer with tabs, cursor position and file info. |
| Activity viewer | Toolbar area showing running tasks and their progress. |
| Jump bar | Breadcrumb/path navigation above the editor. |
| Tab bar | Per-editor row of open file tabs. |
| Command palette | Fuzzy-searchable command list in a child panel. |
| Quick open | Fuzzy file-opening panel. |
| Notification panel | In-app notification overlay. |
| Workspace panel | Shared SwiftUI tabbed-sidebar container used by navigator and inspector. |

## Editor engine terms

| Term | Meaning | Owner |
|---|---|---|
| `SourceEditor` | SwiftUI `NSViewControllerRepresentable` that hosts the editor controller. | CodeEditSourceEditor |
| `TextViewController` | AppKit controller owning text view, gutter, minimap, find panel, folding, highlighter. | CodeEditSourceEditor |
| `TextView` | Custom `NSView`/`NSTextContent`/`NSTextInputClient` for code text. | CodeEditTextView |
| `TextLayoutManager` | Lays out visible lines; owns line storage and typesetting. | CodeEditTextView |
| `TextLineStorage` | Balanced/ordered storage of line metadata (not text). | CodeEditTextView |
| `Typesetter` | Computes line breaks and fragment layout for a line. | CodeEditTextView |
| Line fragment | A visual line of text within a logical line. | CodeEditTextView |
| `TextSelectionManager` | Maintains and draws one or more selections. | CodeEditTextView |
| `CEUndoManager` | `UndoManager` subclass with grouped text mutations. | CodeEditTextView |
| `TextViewCoordinator` | Protocol for objects attached to a text view's lifecycle. | CodeEditSourceEditor |
| `HighlightProviding` | Protocol for a source of highlight ranges (tree-sitter, LSP). | CodeEditSourceEditor |
| `Highlighter` | Aggregates providers and applies coalesced styles. | CodeEditSourceEditor |
| `TreeSitterClient` | Tree-sitter-based highlight provider. | CodeEditSourceEditor |
| Semantic token | LSP-provided token type/modifier range used for highlighting. | LSP + app |

## Language-server terms

| Term | Meaning |
|---|---|
| LSP | Language Server Protocol. |
| `LSPService` | App singleton managing clients keyed by language + workspace. |
| `LanguageServer<DocumentType>` | App wrapper around one LSP client, document map, capabilities and cache. |
| `InitializingServer` | LanguageClient type that performs the initialize handshake. |
| `JSONRPCServerConnection` | JSON-RPC connection over a data channel. |
| `DataChannel.localProcessChannel` | LanguageClient helper that spawns a local process and connects stdio. |
| Registry | Mason-based catalog of installable language servers and tools. |
| `RegistryItem` | One registry entry with package source and install method. |
| `LanguageServerBinary` | Executable path, arguments and environment for a server. |
| `LanguageServerFileMap` | Weak map of open documents and their LSP version numbers. |
| `LSPContentCoordinator` | Text-view coordinator that forwards edits to the LSP. |
| `SemanticTokenMap` | Maps LSP token legend to editor captures/modifiers. |

## Task and terminal terms

| Term | Meaning |
|---|---|
| `CETask` | User-defined task: name, command, working directory, env vars. Persisted per workspace. |
| `CEActiveTask` | One running instance of a `CETask`, with status, output view and signals. |
| `TaskManager` | Per-workspace owner of active tasks and selection. |
| `CETaskStatus` | `notRunning`, `running`, `stopped`, `finished`, `failed` |
| `CEActiveTaskTerminalView` | SwiftTerm-based PTY view that runs a task command. |
| `CELocalShellTerminalView` | SwiftTerm-based interactive shell view. |
| `TerminalCache` | Global UUID → terminal view cache that keeps shells alive. |
| Shell integration | Injected bash/zsh scripts for pre-exec/pre-cmd notifications. |
| PTY | Pseudo-terminal pair used by SwiftTerm `LocalProcess`. |

## Git terms

| Term | Meaning |
|---|---|
| `GitClient` | Thin typed wrapper over `git` shell commands. |
| `SourceControlManager` | Observable per-workspace Git state and operations. |
| `GitStatus` | Index/worktree change status (`none`, `modified`, `untracked`, etc.). |
| `GitChangedFile` | File path + status + staged status + optional original path. |
| `GitBranch` | Local or remote branch model. |
| `GitRemote` | Remote name, URL and branches. |
| `GitStashEntry` | Stash entry with index and message. |
| Porcelain v2 | NUL-separated `git status` machine format parsed by the app. |

## Extension terms

| Term | Meaning |
|---|---|
| ExtensionKit | Apple framework for discovering and hosting app extensions. |
| `codeedit.extension` | Custom extension point declared by the app. |
| `AppExtensionIdentity` | System identity of an installed extension. |
| `CodeEditExtension` | CodeEditKit protocol an extension implements. |
| `ExtensionKind` | Feature category an extension exposes (settings, sidebar navigator/inspector…). |
| `ExtensionSceneView` | SwiftUI/AppKit host for an extension's UI scene over XPC. |
| Finder Sync | Apple app-extension mechanism used by `OpenWithCodeEdit`. |

## Persistence terms

| Term | Meaning |
|---|---|
| `SettingsData` | Codable global settings aggregate. |
| `@AppSettings` | Property wrapper that reads/writes a key path in `Settings.shared`. |
| `CEWorkspaceSettingsData` | Codable per-workspace project and task settings. |
| Workspace state | `UserDefaults` dictionary keyed by workspace URL. |
| `EditorStateRestoration` | GRDB-backed cursor/scroll store. |
| `UndoManagerRegistration` | Per-workspace map of file path to undo manager. |

## Domain model

```mermaid
classDiagram
    class WorkspaceDocument {
      +fileURL
      +displayName
      +editorManager
      +workspaceFileManager
      +sourceControlManager
      +taskManager
      +workspaceSettingsManager
      +searchState
    }
    class CEWorkspaceFile {
      +id
      +url
      +parent
      +isFolder
      +gitStatus
      +fileDocument
    }
    class CodeFileDocument {
      +content: NSTextStorage
      +sourceEncoding
      +language
      +contentCoordinator
    }
    class EditorManager {
      +editorLayout
      +activeEditor
    }
    class EditorLayout
    class SplitViewData
    class Editor {
      +tabs
      +selectedTab
      +temporaryTab
      +history
    }
    class EditorInstance {
      +file
      +cursorPositions
      +scrollPosition
    }
    class CETask
    class CEActiveTask
    class SourceControlManager

    WorkspaceDocument *-- EditorManager
    WorkspaceDocument *-- SourceControlManager
    WorkspaceDocument --> CEWorkspaceFile : root tree
    EditorManager *-- EditorLayout
    EditorLayout *-- SplitViewData
    EditorLayout *-- Editor
    Editor *-- EditorInstance
    EditorInstance --> CEWorkspaceFile
    CEWorkspaceFile --> CodeFileDocument
    WorkspaceDocument --> CETask
    CETask --> CEActiveTask
```
