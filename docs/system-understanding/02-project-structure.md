# 02 — Project Structure

Status: VERIFIED from the checkout.

## Top level

| Path | Responsibility | Notes |
|---|---|---|
| `CodeEdit/` | Main macOS app target | 663 tracked files |
| `CodeEditTests/` | Unit/integration test target | 47 files |
| `CodeEditUITests/` | XCUITest target | 11 files |
| `CodeEditUI/` | Reusable UI support source | One file: `src/Preferences/ViewOffsetPreferenceKey.swift`; most UI lives under `CodeEdit/Features/CodeEditUI` |
| `OpenWithCodeEdit/` | Finder Sync app extension target | `FinderSync.swift`, assets, `Info.plist`, entitlements |
| `CodeEdit.xcodeproj/` | Xcode project, schemes and SPM resolution | `project.pbxproj`, `xcshareddata/xcschemes`, `project.xcworkspace/.../Package.resolved` |
| `Configs/` | Per-channel xcconfig files | `Alpha`, `Beta`, `Debug`, `Pre`, `Release` |
| `DefaultThemes/` | 18 bundled `.cetheme` files | Copied into app resources |
| `Resources/` | `dmgBackground.png` | Used by release DMG workflow |
| `ProductIcons/` | `.icon` bundles for Alpha/Beta/Dev/Pre/Release | Referenced by xcconfig `CE_APPICON_NAME` |
| `AppCast/` | Jekyll site that renders the Sparkle appcast | `_config.yml`, `appcast.xml`, `_includes/appcast.inc`, signature plugin |
| `Documentation.docc/` | DocC catalog | Partly stale; see `20-known-issues-and-technical-debt.md` |
| `.github/` | CI workflows, issue templates, release drafter, scripts | See `17-build-and-distribution.md` |

No root `Package.swift` exists. Dependencies are declared in the Xcode project and resolved by
SwiftPM inside Xcode.

## Main app source tree (`CodeEdit/`)

Top-level files:

| File | Role |
|---|---|
| `CodeEditApp.swift` | `@main` SwiftUI `App`; registers services; installs swizzles |
| `AppDelegate.swift` | `NSApplicationDelegate`; launch, open, terminate, LSP/task shutdown |
| `WorkspaceView.swift` | SwiftUI root of the main workspace window content |
| `WorkspaceSheets.swift` | Git operation sheets and alerts |
| `WindowObserver.swift` | Publishes the current `NSWindow` into the environment |
| `World.swift` | Tiny composition root: `currentWorld.shellClient` |
| `SceneID.swift` | IDs for SwiftUI scenes: welcome, about, extensions, settings |

Feature directories under `CodeEdit/Features/`:

| Directory | Responsibility |
|---|---|
| `About/` | About scene content, contributors, acknowledgements parsed from `Package.resolved` |
| `ActivityViewer/` | Task activity UI and notification models |
| `CEWorkspace/` | File tree, file manager, FSEvents stream, file operations, icons |
| `CEWorkspaceSettings/` | Workspace settings model, task list/editing UI |
| `CodeEditUI/` | Shared SwiftUI components and styles (search fields, panels, segmented control, effect views) |
| `Commands/` | Command palette state and view |
| `Documents/` | `NSDocument` subclasses, window/split controllers, search indexer, workspace state |
| `Editor/` | Editor layout, tab groups, tab bar, jump bar, file views, state restoration |
| `Extensions/` | Extension discovery/manager/host UI |
| `Feedback/` | Feedback window and GitHub issue submission model |
| `InspectorArea/` | File inspector, Git history inspector, internal development inspector |
| `Keybindings/` | Keyboard shortcut model, command registry, modifier observer |
| `LSP/` | Language server service, client wrapper, capabilities, registry, semantic tokens |
| `NavigatorArea/` | Project, source control and find navigators |
| `Notifications/` | In-app notification center and system notification bridge |
| `OpenQuickly/` | Quick open panel |
| `Search/` | Fuzzy search and search result models |
| `Settings/` | Global settings model, pages, views, theme management, updater |
| `SourceControl/` | Git client, accounts (GitHub/GitLab/Bitbucket), clone UI, repository UI models |
| `SplitView/` | Custom SwiftUI split view used for editor groups |
| `StatusBar/` | Status bar and its items |
| `Tasks/` | Task execution model and toolbar items |
| `TerminalEmulator/` | SwiftTerm-based terminal, shell detection, shell integration, cache |
| `UtilityArea/` | Terminal/debug/output drawer |
| `Welcome/` | Welcome window actions |
| `WindowCommands/` | SwiftUI `Commands` for the main menu |

Supporting trees:

| Directory | Responsibility |
|---|---|
| `CodeEdit/Utils/` | Dependency injection, environment keys, extensions, formatters, Keychain, shell client |
| `CodeEdit/ShellIntegration/` | Bash/zsh injection scripts shipped in the app bundle |
| `CodeEdit/Localization/` | `en.lproj/Localizable.strings` and helper |
| `CodeEdit/Assets.xcassets/` | Colors, icons, app accent |
| `CodeEdit/Preview Content/` | Xcode preview assets |
| `CodeEdit/Resources/` | App resources such as DMG background |

## Tests

`CodeEditTests/` mirrors features: documents/indexer/search, editor restoration and undo,
LSP document sync and semantic tokens, fuzzy search, Git client, tasks, terminal shell
integration, utility area, Welcome recent projects, workspace settings, and workspace file
manager. `CodeEditUITests/` covers app launch helpers, project navigator, terminal utility,
tasks menu, hide-interface and window-close commands.

## Architectural boundary summary

- **AppKit document/shell layer**: `Documents/Controllers`, `WorkspaceDocument`, `CodeEditWindowController`, `CodeEditSplitViewController`.
- **SwiftUI feature layer**: everything under `Features/*/Views`, `WorkspaceView`.
- **Service layer**: `LSPService`, `SourceControlManager`, `TaskManager`, `NotificationManager`, `ExtensionManager`, `RegistryManager`.
- **External engine layer**: CodeEditSourceEditor/TextView, SwiftTerm, LanguageClient/JSONRPC, GRDB, Sparkle.
