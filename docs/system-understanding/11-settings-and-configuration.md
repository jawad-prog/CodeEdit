# 11 — Settings and Configuration

Status: VERIFIED from source.

## Two settings systems

| System | Type | File |
|---|---|---|
| Global app settings | `Settings` singleton + `SettingsData` | `Features/Settings/Models/Settings.swift`, `SettingsData.swift` |
| Workspace settings | `CEWorkspaceSettings` + `CEWorkspaceSettingsData` | `Features/CEWorkspaceSettings/Models/*` |

They serve different scopes and do not share a schema.

## Global settings

`Settings` is an `ObservableObject` singleton:

```swift
final class Settings: ObservableObject {
    static let shared = Settings()
    @Published var preferences: SettingsData
    static subscript<T>(_ path: WritableKeyPath<SettingsData, T>, suite: Settings = .shared) -> T
}
```

Persistence:
- Location: `~/Library/Application Support/CodeEdit/settings.json`
  (`Settings.baseURL`, `settingsURL`).
- On init, the JSON is decoded into `SettingsData`; a missing or invalid file returns defaults.
- Every `preferences` change is throttled for 2 seconds on the main run loop, then encoded and
  written atomically as pretty-printed JSON.
- The file is created by the encoder on first save. The directory creation code is best-effort
  (`try?`).

`SettingsData` is a `Codable, Hashable` aggregate:

```
general, accounts, navigation, theme, textEditing, terminal,
sourceControl, keybindings, search, languageServers, developerSettings
```

Every sub-struct implements `init(from:)` with `decodeIfPresent` and defaults so that adding a
field does not reset other settings.

Access patterns:
- Direct: `Settings.shared.preferences...`, `Settings[\.general]`.
- SwiftUI: `@AppSettings(\.general.showEditorJumpBar) var showEditorJumpBar`.
- Environment: `SettingsInjector` injects `SettingsData` into `\.settings`.

`@AppSettings` (`AppSettings.swift`) is a `DynamicProperty`:
- `wrappedValue` get/set reads and writes `Settings.shared.preferences` directly.
- `projectedValue` returns a `Binding` over the same key path.
- It also stores an `Environment<T>` for the matching key path, so an injected environment value
  participates in view invalidation. The actual value still comes from the singleton.

`SettingsInjector` is applied at hosting roots (`CodeEditSplitViewController.viewDidLoad`,
panels, `CodeEditApp` scene environment) so all SwiftUI trees receive settings.

## Settings pages

`SettingsView` declares pages statically:

General, Accounts, Navigation, Themes, Text Editing, Terminal, Search, Source Control,
Locations, Language Servers, Developer.

Each page is a `SettingsPage` with a name, icon and searchable entries. `SettingsData.propertiesOf`
collects per-page search keys. The window is a `NavigationSplitView` with a searchable sidebar.

Sub-models (files under `Features/Settings/Pages/*/Models`):
- `GeneralSettings`
- `AccountsSettings` / `GitAccounts`
- `NavigationSettings`
- `ThemeSettings`
- `TextEditingSettings`
- `TerminalSettings`
- `SearchSettings`
- `SourceControlSettings`
- `KeybindingsSettings`
- `LanguageServerSettings`
- `DeveloperSettings`
- `LocationsSettings` (not part of `SettingsData`; a separate page model)

## Themes

`ThemeModel.shared` (`Features/Settings/Pages/ThemeSettings/Models/ThemeModel.swift`) is a
singleton `ObservableObject`:

- Loads themes from `~/Library/Application Support/CodeEdit/Themes` and the bundled
  `DefaultThemes` directory in the app resources.
- Stores `selectedTheme`, `selectedLightTheme`, `selectedDarkTheme`, and mirrors selections into
  `Settings.theme`.
- Respects `matchAppearance` and the system color scheme.
- `Theme` models editor colors and terminal colors (ANSI, cursor, selection, text, background).

See `12-data-and-persistence.md` for the file locations.

## Keybindings

- `KeybindingManager.shared` loads `default_keybindings.json` from the app bundle into
  `[String: KeyboardShortcutWrapper]`.
- `KeyboardShortcutWrapper` is `Codable` and converts a key plus modifier string into a SwiftUI
  `KeyboardShortcut`.
- `SettingsData.KeybindingsSettings` stores a user dictionary and merges newly added default
  bindings on decode (`appendNew()`), so updates do not lose user entries.
- `CommandManager.shared` holds command-palette commands registered by window controllers.
- `ModifierKeysObserver` tracks modifier state.

## Workspace settings

`CEWorkspaceSettings` (`ObservableObject`) wraps `CEWorkspaceSettingsData` and persists it to:

```
<workspace>/.codeedit/settings.json
```

- Loaded in `init(workspaceURL:)`.
- Saved on every change, throttled 2 seconds on the main queue.
- If the settings object is empty, the file is removed, and the `.codeedit` directory is removed
  if it becomes empty.
- `CEWorkspaceSettingsData` currently contains `project: ProjectSettings` and `tasks: [CETask]`.
- It feeds `TaskManager` and the workspace settings sheet
  (`CEWorkspaceSettingsView`).
- `ProjectSettings` includes project-level metadata; see
  `CEWorkspaceSettingsData+ProjectSettings.swift`.

## Precedence

| Setting kind | Resolution |
|---|---|
| Global editor/terminal/theme/search/git settings | Global `settings.json` only |
| Per-document overrides | `CodeFileDocument.language`, `indentOption`, `defaultTabWidth`, `wrapLines` override globals for that file |
| Workspace project metadata | `.codeedit/settings.json` |
| Workspace tasks | `.codeedit/settings.json` via `CEWorkspaceSettingsData.tasks` |
| Window/panel layout | `UserDefaults` workspace state, not settings |
| Theme selection | `ThemeModel` writes to global settings; actual theme list is files on disk |
| Language server binary | Developer settings `lspBinaries` (not the registry) |

There is no general per-workspace override of editor preferences. The workspace settings schema does not contain them.

## Defaults and migration

- All settings structs decode with defaults, so missing keys are forward/backward compatible.
- There is no explicit settings version number or migration framework. Shape changes rely on
  `decodeIfPresent`.
- `KeybindingsSettings.appendNew()` is the only merge behavior.
- The settings file is plain JSON and is not synced to iCloud.

## Environment propagation

`SettingsInjector` + `\.settings` environment key is the SwiftUI path. Non-SwiftUI code reads the
singleton directly. There is no notification bus for settings changes beyond `ObservableObject`
publication.
