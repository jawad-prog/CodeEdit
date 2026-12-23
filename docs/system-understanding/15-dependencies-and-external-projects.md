# 15 — Dependencies and External Projects

Status: VERIFIED from `Package.resolved`, `project.pbxproj` and `import` statements. Package internals inspected only where noted.

## Resolution source

`CodeEdit.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` (version 3)
pins 34 packages. The Xcode project directly declares 18 of them
(`XCRemoteSwiftPackageReference` entries in `project.pbxproj`). The rest are transitive.

Platform floor: macOS 14 for the app (`MACOSX_DEPLOYMENT_TARGET = 14.0`), while the editor packages
declare macOS 13.

## Direct dependencies

| Name | Repository | Version / revision | Purpose | Importing app files | Criticality |
|---|---|---|---|---|---|
| AboutWindow | CodeEditApp/AboutWindow | 1.0.1 `bdec18e` | About scene | `CodeEditApp.swift`, `AboutFooterView`, `ContributorsView`, `AcknowledgementsView` | Low |
| WelcomeWindow | CodeEditApp/WelcomeWindow | 1.1.0 `cbd5c0d` | Welcome scene, recents store | `CodeEditApp.swift`, Welcome buttons/subtitle, `RecentProjectsMenu`, `CodeEditDocumentController` | Medium |
| CodeEditKit | CodeEditApp/CodeEditKit.git | 0.1.2 `ad28213` | Extension API, XPC protocol, sidebar/settings scenes | `ExtensionsManager`, `ExtensionInfo`, `ExtensionSceneView`, `NavigatorTab`, `InspectorTab`, `EditorCommands`, `ExtensionCommands` | High (extensions) |
| CodeEditSourceEditor | CodeEditApp/CodeEditSourceEditor | 0.15.1 `ee0c00a` | Editor controller and SwiftUI view | 13 app files including `CodeFileView`, `CodeFileDocument`, `EditorInstance`, `SemanticToken*`, `Theme.swift` | Very high |
| CodeEditSymbols | CodeEditApp/CodeEditSymbols | 0.2.3 `ae69712` | Custom SF Symbols | status bar, contributor row, jump bar, source control history/repo, branch picker, feature icon, `AppDelegate` | Low |
| SwiftTerm | thecoolwinter/SwiftTerm | branch `codeedit` `2f36f54` | Terminal emulation and PTY | 9 files under `TerminalEmulator`, `Tasks/CEActiveTask`, `LocalProcess+sendText`, color init | Very high |
| LanguageClient | ChimeHQ/LanguageClient | 0.8.2 `4f28cc3` | LSP process channel and `InitializingServer` | `LanguageServer`, `LSPService`, `LSPService+Events`, `SemanticTokenMap`, tests | Very high (LSP) |
| LanguageServerProtocol | ChimeHQ/LanguageServerProtocol | 0.14.0 `f7879c7` | LSP types and client methods | 44 app files, mostly `Features/LSP` and `WorkspaceDocument` | Very high (LSP) |
| GRDB | groue/GRDB.swift | 6.29.3 `2cf6c75` | SQLite access | `EditorStateRestoration`, `ExtensionDiscovery` | Medium |
| Sparkle | sparkle-project/Sparkle | 2.3.0 `2a98381` | Auto-update | `SoftwareUpdater`, `MainCommands` | Medium |
| LogStream | Wouter01/LogStream | 1.3.0 `6f83694` | Log stream UI for output area | `UtilityAreaOutputSource`, `ExtensionUtilityAreaOutputSource`, `UtilityAreaOutputView` | Low/Medium |
| CollectionConcurrencyKit | johnsundell/collectionconcurrencykit | 0.2.0 `b4f23e2` | Async map/compactMap helpers | `OpenQuicklyViewModel`, `ExtensionDiscovery`, fuzzy search | Low |
| swift-collections | apple/swift-collections | 1.1.3 `9bf03ff` | `OrderedCollections`, `DequeModule` | `Editor`, `EditorManager`, `EditorLayout+StateRestoration` | Medium |
| swift-async-algorithms | apple/swift-async-algorithms | 1.0.1 `6ae9a05` | Async chunking of LSP edits | `LSPContentCoordinator` | Medium |
| SwiftUI-Introspect | siteline/SwiftUI-Introspect | 1.3.0 `807f73c` | Access underlying AppKit views | `View+HideSidebarToggle`, `SettingsForm` | Low |
| ZIPFoundation | weichsel/ZIPFoundation | 0.9.20 `22787ff` | Unzip language-server registry | `RegistryManager`, `ZipFoundation+ErrorDescrioption` | Low |
| swift-snapshot-testing | pointfreeco/swift-snapshot-testing | 1.14.2 `bb0ea08` | Snapshot tests | `CodeEditUITests` target (CodeEditUI snapshots) | Test only |
| SwiftLintPlugin | lukepistrol/SwiftLintPlugin | 0.59.1 `3780efc` | Build-time lint plugin | Build phase, no source import | Build only |

## Transitive dependencies

| Name | Repository | Version | Pulled in by (best evidence) | App imports |
|---|---|---|---|---|
| CodeEditTextView | CodeEditApp/CodeEditTextView | 0.12.1 `d7ac3f1` | CodeEditSourceEditor | 10 app files (+ 3 test files) |
| CodeEditLanguages | CodeEditApp/CodeEditLanguages | 0.1.20 `331d5db` | CodeEditSourceEditor | 7 app files (+ 1 test file) |
| TextFormation | ChimeHQ/TextFormation | 0.9.0 | CodeEditSourceEditor | none directly |
| TextStory | ChimeHQ/TextStory | 0.9.1 | CodeEditTextView | `CodeFileDocument.swift` |
| SwiftTreeSitter | ChimeHQ/SwiftTreeSitter | 0.25.0 | CodeEditLanguages/CodeEditSourceEditor | none directly |
| tree-sitter | tree-sitter/tree-sitter | 0.25.8 | CodeEditLanguages | none directly |
| JSONRPC | ChimeHQ/JSONRPC | 0.9.0 | LanguageClient | `LanguageServer`, `LSPService`, tests |
| ProcessEnv | ChimeHQ/ProcessEnv | 1.0.0 | LanguageClient | none |
| Queue | mattmassicotte/Queue | 0.1.4 | LanguageClient | none |
| Rearrange | ChimeHQ/Rearrange | 2.0.0 | LanguageClient | none |
| Semaphore | groue/Semaphore | 0.1.0 | GRDB | none |
| ConcurrencyPlus | ChimeHQ/ConcurrencyPlus | 0.4.2 | CodeEditKit | `ExtensionsManager.swift` |
| AnyCodable | Flight-School/AnyCodable | 0.6.7 | CodeEditKit or another package | none found |
| FSEventsWrapper | Frizlab/FSEventsWrapper | 2.1.0 | Not determined | none found |
| swift-glob | davbeck/swift-glob | 0.2.0 | Not determined | none found |
| swift-syntax | apple/swift-syntax | 509.1.1 | SwiftLintPlugin or LanguageServerProtocol tooling | none |

"Not determined" means no app import exists and the transitive origin was not traced into every package's `Package.swift`. This is an UNKNOWN with low architectural impact.

## Detailed notes on the critical dependencies

### CodeEditSourceEditor (`ee0c00a`, v0.15.1)

- Product: `CodeEditSourceEditor`.
- Depends on CodeEditTextView, CodeEditLanguages, CodeEditSymbols, TextFormation, SwiftLintPlugin.
- Provides `SourceEditor` (`NSViewControllerRepresentable`), `TextViewController`, `Highlighter`,
  `TreeSitterClient`, `GutterView`, `MinimapView`, folding, find panel, suggestion window and
  `TextViewCoordinator`.
- The app's main integration is `CodeFileView.swift`.
- Replacement would require reimplementing editor UI, highlighting and coordinator plumbing.
  Direct replacement is not realistic; it is the editor.

### CodeEditTextView (`d7ac3f1`, v0.12.1)

- Product: `CodeEditTextView` plus an Objective-C helper target.
- Depends on TextStory and swift-collections.
- Provides the custom high-performance `TextView`, `TextLayoutManager`, `TextLineStorage`,
  `Typesetter`, `TextSelectionManager`, `CEUndoManager`, attachments and marked text.
- Used directly by the app for `TextView`, `TextViewController`, `IndentOption`,
  `InvisibleCharactersConfiguration`, `CursorPosition`, `CEUndoManager` and related types.
- Critical path for every keystroke.

### CodeEditLanguages (`331d5db`, v0.1.20)

- Provides `CodeLanguage`, language detection from URL/prefix/suffix, tree-sitter language mapping and queries.
- Used by the app for language detection, LSP language mapping and the file inspector.
- Grammars are compiled into the package; adding a language requires a package update.

### CodeEditSymbols (`ae69712`, v0.2.3)

- Supplies named SF Symbol assets used for Git and UI icons. Non-critical but pervasive in the UI.

### CodeEditKit (`ad28213`, v0.1.2)

- Public extension API. The app imports it for `ExtensionKind`, sidebar stores, environment publishing and the XPC protocol.
- Extension compatibility depends on this package's stability.

### LanguageClient / LanguageServerProtocol / JSONRPC

- `LanguageClient` owns process launching (`DataChannel.localProcessChannel`),
  `InitializingServer`, `JSONRPCServerConnection` and server event sequences.
- `LanguageServerProtocol` supplies every LSP request/response/notification type.
- `JSONRPC` frames messages.
- These three are the whole LSP stack. The app adds process configuration, document tracking,
  semantic tokens and a mostly unused capability layer.

### SwiftTerm (`2f36f54`, branch `codeedit`)

- A CodeEdit-maintained fork. It is pinned by branch, not a version tag, so resolution is not
  reproducible by semantic version. This is a supply-chain and reproducibility risk.
- The app subclasses/uses `Terminal`, `LocalProcess`, `TerminalView`, `TerminalOptions`,
  `PseudoTerminalHelpers`, `Color` and environment helpers.
- `CELocalShellTerminalView` is a deliberate copy of `LocalProcessTerminalView` behavior with
  `CETerminalView`.
- Replacing it means replacing the terminal emulator and PTY layer.

### GRDB (`2cf6c75`, v6.29.3)

- Not the primary app database. Used for `editor-restoration.db` and for reading/writing
  LaunchServices' extension-election SQLite file.
- Alternative: plain SQLite3 or `NSUserDefaults` for cursor state, though the migration support is convenient.

### Sparkle (`2a98381`, v2.3.0)

- `SoftwareUpdater` wraps `SPUStandardUpdaterController` and `SPUUpdaterDelegate`.
- Appcast URL is derived from the latest GitHub release tag, with a fallback appcast URL.
- `Info.plist` has `SUFeedURL`, `SUPublicEDKey`, `SUEnableInstallerLauncherService` and
  `SUEnableJavaScript`.
- Release signing/generation happens in CI (see `17-build-and-distribution.md`).

### WelcomeWindow / AboutWindow

- SwiftUI scenes supplied by CodeEdit-owned packages. Their internals were not inspected in this investigation.
- Welcome supplies a `RecentsStore` used by the document controller and recent-projects menu.

## Related CodeEdit projects

| Project | Present here? | Role |
|---|---|---|
| CodeEdit | yes | Main app |
| CodeEditSourceEditor | external dependency | Editor controller |
| CodeEditTextView | external dependency | Text view and layout |
| CodeEditLanguages | external dependency | Grammars and language detection |
| CodeEditSymbols | external dependency | Custom SF Symbols |
| CodeEditKit | external dependency | Extension API |
| CodeEditCLI | no | Not present in this repository or dependency graph |

## Dependency health observations

- Most pins are semantic versions; SwiftTerm is a branch pin, which is the weakest reproducibility point.
- `swiftlintplugin` is a build plugin, and the CI also runs `swiftlint --strict` separately.
- Several resolved packages are not imported by app code (`AnyCodable`, `FSEventsWrapper`, `swift-glob`); they are indirect.
- The editor and LSP packages are all CodeEdit/ChimeHQ projects, so upstream API changes directly affect the app.
