# 06 — Editor Engine

Status: VERIFIED for the app integration and for the pinned package source inspected at
`/tmp/opencode/deps/CodeEditSourceEditor` (`ee0c00a`, v0.15.1) and
`/tmp/opencode/deps/CodeEditTextView` (`d7ac3f1`, v0.12.1).

## Ownership

The CodeEdit app does **not** implement text editing. It configures and hosts two CodeEdit
packages:

- `CodeEditSourceEditor` v0.15.1: editor controller, highlighting orchestration, gutter,
  minimap, folding, find panel, completion popup infrastructure, TextFormation integration.
- `CodeEditTextView` v0.12.1: the actual `TextView`, line-based layout, text storage,
  selection manager, undo manager, key handling, insertion/deletion.

The app owns:
- The `NSTextStorage` instance (`CodeFileDocument.content`).
- File read/write and encoding.
- Editor state (cursor, scroll, find text) per tab (`EditorInstance`).
- Configuration mapping from settings.
- The list of highlight providers.
- The undo manager lifetime per workspace file (`UndoManagerRegistration`).
- LSP document synchronization and semantic token supply.

## App-side composition

`CodeEdit/Features/Editor/Views/CodeFileView.swift` is the single place where the editor is
constructed:

```swift
SourceEditor(
    codeFile.content ?? NSTextStorage(),
    language: codeFile.getLanguage(),
    configuration: SourceEditorConfiguration(...),
    state: Binding(... SourceEditorState(cursorPositions:scrollPosition:findText:replaceText:) ...),
    highlightProviders: highlightProviders,
    undoManager: undoRegistration.manager(forFile: editorInstance.file),
    coordinators: textViewCoordinators
)
```

Coordinators, in order (`CodeFileView.init`):
1. `editorInstance.rangeTranslator` — maps ranges to line counts, moves lines.
2. `codeFile.contentCoordinator` (`CombineCoordinator`) — publishes text updates; the app uses
   its `textUpdatePublisher` to mark the document edited.
3. `codeFile.languageServerObjects.textCoordinator` (`LSPContentCoordinator`) — sends edits to
   the language server.

Highlight providers (`CodeFileView.init`):
1. `codeFile.languageServerObjects.highlightProvider` (LSP semantic tokens).
2. `treeSitterClient` (`TreeSitterClient` from CodeEditSourceEditor).

Not passed: `completionDelegate` and `jumpToDefinitionDelegate`. The package supports both, but
the app has no completion or jump-to-definition delegate in this checkout. This is a NOT
IMPLEMENTED app-level feature, not a package limitation.

The view is keyed with `.id(ObjectIdentifier(codeFile))` so it rebuilds when the document object
changes. A second `@State treeSitterClient` property exists but is unused; `treeSitter` is the
one used in the provider list.

## Editor configuration

`SourceEditorConfiguration` is assembled from `@AppSettings` values:

| Section | Settings mapped |
|---|---|
| `appearance` | theme editor theme, theme background, font, line-height multiple, letter spacing, wrap lines, system cursor, tab width, bracket-pair emphasis |
| `behavior` | editability, indent option (spaces count or tab), reformat-at-column |
| `layout` | overscroll percentage, content insets from environment, 2pt top text inset |
| `peripherals` | gutter, minimap, reformatting guide, folding ribbon, invisible characters, warning characters |

Theme values come from `ThemeModel.shared.selectedTheme`, converted to `EditorTheme`
(`Settings/Pages/ThemeSettings/Models/Theme.swift`).

## CodeEditTextView architecture (pinned source)

`CodeEditTextView/Sources/CodeEditTextView/TextView/TextView.swift` documents:

```
TextView
|-> NSTextStorage              Base text storage.
|-> TextLayoutManager          Creates, manages, and lays out text lines.
|  |-> TextLineStorage         Extremely fast object for storing and querying lines of text. Does not store text.
|  |-> [TextLine]              Represents a line of text.
|  |   |-> Typesetter          Calculates line breaks and other layout information for text lines.
|  |   |-> [LineFragment]      Represents a visual line of text, stored in an internal line storage object.
|  |-> [LineFragmentView]      Reusable line fragment view that draws a line fragment.
|  |-> MarkedRangeManager      Manages marked ranges, updates layout if needed.
|-> TextSelectionManager       Maintains, modifies, and renders text selections
|  |-> [TextSelection]         Represents a range of selected text.
```

Key properties:
- `TextView` is `NSView` + `NSTextContent` and conforms to `NSTextInputClient` for system text
  input and marked text.
- It is optimized for line-based documents and explicitly does not aim for `NSTextView` feature
  parity.
- `TextLayoutManager` stores lines in `TextLineStorage<TextLine>`, lays out only visible lines plus
  `verticalLayoutPadding` (default 350 points), and supports wrapping, line-height multipliers,
  horizontal insets and render delegates.
- `TextSelectionManager` maintains multiple `TextSelection`s and draws/fills selection rects.
- `CEUndoManager` is an `UndoManager` subclass that records `TextMutation` groups with inverse
  mutations. It groups edits (for example, breaking groups on newlines and grouping pasted text)
  and can be explicitly grouped with `beginGrouping`/`endGrouping`.
- `MarkedTextManager`, `TextAttachmentManager`, `InvisibleCharactersDelegate` and a reuse queue
  for line fragment views support IME, attachments, invisible characters and drawing efficiency.
- Key handling is split across `TextView+KeyDown`, `+Insert`, `+Delete`, `+Move`, `+Select`,
  `+CopyPaste`, `+Drag`, `+ColumnSelection`, `+NSTextInput`, `+UndoRedo`, `+ReplaceCharacters`.

## CodeEditSourceEditor architecture (pinned source)

`SourceEditor` is an `NSViewControllerRepresentable` producing `TextViewController`.
`TextViewController` (`Sources/CodeEditSourceEditor/Controller/TextViewController.swift`) owns:

- `NSScrollView`, `TextView`, `GutterView`, `MinimapView`, `ReformattingGuideView`.
- `Highlighter` and highlight providers.
- `CEUndoManager` (or the injected one).
- Find panel controller (`FindViewController` and `FindPanelViewModel`).
- Line folding (`LineFoldCalculator` actor, `LineFoldStorage`, `LineFoldRibbonView`).
- Invisible-character coordinator.
- `TextFormation` filters/state for pair completion, indentation, whitespace handling.
- A child completion popup (`SuggestionController`) and jump-to-definition model.
- Coordinators conforming to `TextViewCoordinator` (including the app's `LSPContentCoordinator`).

The controller is configured by value-type `SourceEditorConfiguration`; updates are diffed in
`SourceEditor.updateNSViewController` to avoid reloading the text view on every SwiftUI update.

### Highlighting pipeline

`Highlighting/Highlighter.swift` documents the hierarchy:

```
Highlighter
  - highlightProviders[]
  - styledRangeContainer
  + refreshHighlightsIn(range:)

StyledRangeContainer -> RangeStore[] per provider
        ^
HighlightProviderState[] (valid/invalid ranges, async queries)
        ^
HighlightProviding objects (tree-sitter, LSP, spellcheck)
```

- `Highlighter` queries only the visible range (`VisibleRangeProvider`) plus invalidation.
- Each provider has an independent `RangeStore`, and styles are coalesced by
  `StyledRangeContainer`.
- `TreeSitterClient` implements `HighlightProviding` using a SwiftTreeSitter parse tree.
  It processes edits incrementally, with a max synchronous edit length of 1,024, max synchronous
  content length of 1,000,000, max synchronous query length of 4,096, a match limit of 256, and
  asynchronous parsing beyond those thresholds (`TreeSitterClient.Constants`).
- `CodeLanguage` from `CodeEditLanguages` selects the tree-sitter grammar and query.

### Semantic token pipeline

App-side files under `Features/LSP/Features/SemanticTokens`:
- `SemanticTokenMap` maps LSP token types/modifiers to editor capture names and modifiers using
  the server's `SemanticTokensLegend`.
- `SemanticTokenStorage` / `GenericSemanticTokenStorage` decode the LSP relative integer encoding
  into ranges, support full replacement and deltas, and track `lastResultId`.
- `SemanticTokenHighlightProvider` conforms to `HighlightProviding`:
  - On document change it requests tokens or a delta from `LanguageServer`.
  - It answers `queryHighlightsFor` from stored tokens, clamped to the requested range.
  - It defers `applyEdit` completions until fresh tokens arrive.
- The LSP server's semantic token capability decides whether `highlightMap` exists
  (`LanguageServer.init`).

### Document synchronization

`LSPContentCoordinator` is a `TextViewCoordinator` and `TextViewDelegate`:
- `willReplaceContentsIn` converts the NSRange to an LSP range **before** the edit.
- `didReplaceContentsIn` yields `(uri, range, string)` to an `AsyncStream`.
- A detached task chunks events every 250 ms (`AsyncAlgorithms.chunked(by:repeating:clock:)`) and
  calls `LanguageServer.documentChanged`.
- `LanguageServer+DocumentSync` sends either full-document or incremental changes based on the
  server's `textDocumentSync` capability, increments document version for incremental sync, and
  then notifies the semantic token provider.

## Data flow: user input to rendered UI

```mermaid
sequenceDiagram
    participant User
    participant TV as TextView (CodeEditTextView)
    participant TS as NSTextStorage
    participant LM as TextLayoutManager
    participant SM as TextSelectionManager
    participant UM as CEUndoManager
    participant HL as Highlighter
    participant TSit as TreeSitterClient
    participant LSPC as LSPContentCoordinator
    participant LSP as LanguageServer
    participant STP as SemanticTokenHighlightProvider

    User->>TV: key event / IME / paste
    TV->>TV: key handling, TextFormation filters
    TV->>TS: replace characters
    TV->>UM: register mutation
    TV->>LM: invalidate layout
    LM->>LM: relayout visible lines, typeset fragments
    TV->>SM: update selections
    TV->>HL: text changed notification
    HL->>TSit: query visible range
    TSit->>TSit: incremental parse / async query
    TSit-->>HL: highlight ranges
    HL-->>TV: apply attributes
    LSPC->>LSPC: capture LSP range, yield edit
    LSPC->>LSP: documentChanged (250ms chunks)
    LSP->>STP: documentDidChange()
    STP->>LSP: request semantic tokens or delta
    LSP-->>STP: tokens
    STP-->>HL: invalidated index set
    HL->>TV: redraw highlighted range
```

## Undo and redo

- `UndoManagerRegistration` is a per-workspace `ObservableObject` that keeps one `CEUndoManager`
  per file path for the workspace session (`Editor/Models/Restoration/UndoManagerRegistration.swift`).
- It is an observer of `CEWorkspaceFileManager`; when a file changes on disk and is not open in
  any editor, its undo manager is dropped.
- `WorkspaceDocument` injects it as an `EnvironmentObject`.
- `CodeFileDocument.read(from:)` registers an undo mutation for a full-content replacement when
  an already-open file changes externally (`registerContentChangeUndo`).
- Undo stacks survive tab close because they are not owned by `CodeFileDocument` or
  `CEWorkspaceFile`.

## Find and replace

Two layers exist:

1. **In-editor find**: `FindViewController`/`FindPanelViewModel` in CodeEditSourceEditor, with
   find text and replace text bound through `SourceEditorState` and `EditorInstance`
   (`findTextSubject`, `replaceTextSubject`). The app's `EditorInstance` mirrors these to the
   workspace `SearchState`.
2. **Workspace find and replace**: `WorkspaceDocument.SearchState` uses a Search Kit (`SKIndex`)
   index through `SearchIndexer` (see `07-workspace-and-document-management.md`). Replace writes
   files directly to disk with `String.replacingOccurrences` and `write(to:atomically:)`
   (`WorkspaceDocument+FindAndReplace.swift`).

The two layers are separate implementations.

## Line numbers, folding, minimap, gutter

- Gutter is `GutterView` in CodeEditSourceEditor; it is a scroll-view ruler that draws line
  numbers and selected-line backgrounds, and adjusts text insets when its width changes.
- Folding is indentation-based by default (`LineIndentationFoldProvider`), computed by the
  `LineFoldCalculator` actor from a stream of text changes.
- Minimap is a separate `MinimapView` that reuses layout and selection delegates.
- The app toggles each via `TextEditingSettings` (`showGutter`, `showMinimap`,
  `showFoldingRibbon`).

## Large-file and performance behavior

VERIFIED from package source and app docs:
- Lazy line storage and visible-range layout avoid laying out the whole document.
- Tree-sitter falls back to asynchronous parsing above the thresholds listed above.
- Semantic token highlighting stores only token runs and responds to visible ranges.
- `CodeFileDocument.content` is deliberately not `@Published` to avoid a full string comparison
  on every keystroke (`CodeFileDocument.swift` comments).
- LSP changes are chunked every 250 ms.
- `EditorManager.flattenedEditors` is cached and invalidated explicitly
  (`EditorManager.swift` lines 36-45), with a comment that the caching is "temporary and not
  optimized".
- Scroll-position updates are debounced 0.1 s before persistence (`EditorInstance.init`).

Not verified: real-world latency on very large files. No benchmark was run in this environment.

## Editor features present vs absent

| Feature | State | Evidence |
|---|---|---|
| Multiple cursors/selections | Present in TextView | `TextSelectionManager`, `TextView+ColumnSelection` |
| Undo/redo | Present | `CEUndoManager`, `UndoManagerRegistration` |
| Syntax highlighting | Present | tree-sitter provider + semantic tokens |
| Folding | Present | `LineFolding` in CodeEditSourceEditor |
| Minimap | Present | `Minimap` in CodeEditSourceEditor |
| Gutter/line numbers | Present | `GutterView` |
| Find/replace in editor | Present | `Find` in CodeEditSourceEditor |
| LSP semantic highlighting | Present | `SemanticTokenHighlightProvider` |
| LSP completion UI | NOT IMPLEMENTED at app level | no `completionDelegate` passed in `CodeFileView` |
| Jump to definition UI | NOT IMPLEMENTED at app level | no `jumpToDefinitionDelegate` passed |
| Snippets | Package-level capability only; no app integration found | no snippet service in app source |
