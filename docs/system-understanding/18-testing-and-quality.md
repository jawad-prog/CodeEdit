# 18 — Testing and Quality

Status: VERIFIED by reading test sources and the test plan. Tests were **not executed** in this investigation environment (Linux host, no Xcode/macOS SDK).

## Test infrastructure

| Item | Value |
|---|---|
| Unit/integration target | `CodeEditTests` (47 Swift files) |
| UI target | `CodeEditUITests` (11 Swift files) |
| Test plan | `CodeEditTestPlan.xctestplan` |
| Frameworks | XCTest and Swift Testing (`import Testing`, `@Test`) |
| Snapshot library | `swift-snapshot-testing` 1.14.2 |
| CI command | `xcodebuild ... clean test` via `.github/scripts/test_app.sh` |
| CI runner | self-hosted macOS |

Helpers:
- `CodeEditTests/Utils/withTempDir.swift` and `TemporaryFile.swift` for filesystem fixtures.
- `waitForExpectation.swift` for async expectations.
- `NSHapticFeedbackPerformerMock` for split-view haptics.
- `BufferingServerConnection` for LSP transport tests.
- `CodeEditUITests/App.swift`, `Query.swift`, `ProjectPath.swift` for UI-test launch and element queries.

## Coverage map: unit/integration

| Test file | System under test | What it verifies |
|---|---|---|
| `AcknowledgementsTests` | About/acknowledgements | Parsed acknowledgements list is non-empty |
| `TaskNotificationHandlerTests` | Activity viewer | Create/update/delete task notifications, priority, delayed delete |
| `CodeEditUITests` (unit name `CodeEditUIUnitTests`) | Reusable UI components | Snapshot tests for HelpButton, SegmentedControl, EffectView, BranchPicker (all currently skipped) |
| `CodeFileDocumentTests` | File document | UTF-8 read/write, edit notifications |
| `CodeFileDocument+UTTypeTests` | File type detection | Text, JSON, PDF, image, audio, video, unknown, by extension/content |
| `DocumentsUnitTests` | Split view controller | Item count, snapping, haptics |
| `AsyncIndexingTests` | Search indexer | Add and search documents asynchronously |
| `MemoryIndexingTests` | Search indexer | Index file/files/folder, cleanup, close, save/load |
| `MemorySearchTests` | Search indexer | File/folder search, wildcard, removal |
| `WorkspaceDocument+SearchState+FindAndReplaceTests` | Workspace find/replace | Options: containing, matching word, prefix, suffix, regex (empty) |
| `WorkspaceDocument+SearchState+FindTests` | Workspace find | Term preparation, regex, options, case sensitivity |
| `WorkspaceDocument+SearchState+IndexTests` | Workspace indexing | Adding a workspace to the index |
| `EditorStateRestorationTests` | Editor restoration | Cursor/scroll state encode/decode and database behavior |
| `UndoManagerRegistrationTests` | Undo manager lifetime | Registration and cleanup |
| `LanguageServer+CodeFileDocument` | LSP document sync | Open/close notifications, full and incremental change notifications |
| `LanguageServer+DocumentObjects` | LSP document objects | Objects registered on open, cleared on close |
| `Registry` | LSP registry | Registry item parsing/behavior (class is `RegistryTests`, skipped in test plan) |
| `SemanticTokenMapTests` | Semantic tokens | Legend option A/B decoding |
| `SemanticTokenStorageTests` | Semantic tokens | Storage, delta application, range queries |
| `FuzzySearchTests` | Fuzzy search | Normalization, weight, range, search |
| `GitClientTests` | Git status parser | Status parsing |
| `CEActiveTaskTests` | Tasks | Init, run for zsh/bash, exit-code handling, clear output |
| `TaskManagerTests` | Tasks | Init, run, suspend/resume (signal tests disabled) |
| `ShellIntegrationTests` | Terminal | Bash/zsh, login variants |
| `UtilityAreaViewModelTests` | Utility area | Add/remove/replace/init terminals |
| `RecentProjectsTests` | Welcome/recents | `RecentsStore` behavior |
| `CEWorkspaceSettingsTests` | Workspace settings | Settings persistence |
| `CEWorkspaceFileManagerTests` | Workspace file manager | List, directory changes, get, delete, duplicate, add |
| `UnitTests_Extensions` | Utils | Color hex, dates, MD5, and other helpers |

Coverage is strongest in the editor support layer, search/indexing, task models and the file manager.

## Coverage map: UI tests

| Test file | Scenario |
|---|---|
| `TasksMenuUITests` | Task menu, new task |
| `ProjectNavigatorUITests` | Open files and folders in navigator |
| `ProjectNavigatorFileManagementUITests` | New files appear, create files |
| `TerminalUtilityUITests` | Terminal input, terminal keeps data across tab switches |
| `HideInterfaceTests` | Hide-interface commands |
| `WindowCloseCommandTests` | Window close command |

## Skipped tests

The test plan and scheme skip all snapshot suites:
- `CodeEditUIUnitTests` and each snapshot test
- `WelcomeModuleUnitTests` and each snapshot test
- `RegistryTests`

Reasons are not stated in the test plan. Snapshot tests are commonly skipped because they are environment-sensitive. The `RegistryTests` skip is unexplained.

Additionally, two `TaskManagerTests` are disabled in code with the message:
"Not sure why but tasks run in shells seem to never receive signals."

## What is not covered

| Area | Gap |
|---|---|
| `AppDelegate` launch/open/terminate | No tests |
| `CodeEditDocumentController` open routing | No tests |
| Workspace window and split UI | Only split-view unit tests |
| `CodeEditWindowController` toolbar/tabs | No unit tests; some UI tests |
| Settings model and JSON round-trip | No tests |
| Settings UI | No tests |
| Theme loading | No tests |
| LSP service lifecycle/start/stop | Only document sync and token internals |
| LSP registry installers | Registry tests skipped; no package-manager install tests |
| Extension discovery/XPC | No tests |
| Git operations beyond status parsing | No tests |
| SourceControlManager state refresh | No tests |
| Terminal PTY lifecycle | Shell integration and utility model only |
| Finder extension handoff | No tests |
| Persistence: settings, workspace state, keychain | No tests |
| Editor highlighting integration | No tests for tree-sitter results |
| Security bookmarks/sandbox access | No tests |

## Quality tooling

- SwiftLint: `.swiftlint.yml`, package build plugin, CI `--strict`.
- Build scripts promote TODO/FIXME to warnings and forbid `// swiftlint:disable all`.
- Warnings are treated as lint violations in CI (`--strict`).
- No coverage threshold is configured in the test plan.
- No fuzzing, performance benchmarks or snapshot CI was found.

## Assessment

The test suite is meaningful but narrow relative to the app's surface. It gives good protection to the search index, file manager, LSP document sync and task models. It gives little protection to the app lifecycle, window/UI composition, settings, persistence, Git operations and extension system, which are the areas where regressions would be most visible.
