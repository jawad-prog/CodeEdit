# 12 — Data and Persistence

Status: VERIFIED from source. GRDB is **not** the primary application database.

## Inventory

| Store | Technology | Location | Owner | Data |
|---|---|---|---|---|
| Global settings | JSON file | `~/Library/Application Support/CodeEdit/settings.json` | `Settings` | All app preferences, accounts metadata, LSP binaries |
| Workspace settings | JSON file | `<workspace>/.codeedit/settings.json` | `CEWorkspaceSettings` | Project settings, tasks |
| Workspace UI state | `UserDefaults` | `workspaceState-<workspace URL>` | `WorkspaceDocument` | Open tabs, editor layout, split width, panel collapse, utility area, window size, toolbar |
| Window frames | `UserDefaults` | `NSWindow Frame <path>` | AppKit | Per-file/workspace window geometry |
| Editor cursor/scroll | SQLite via GRDB | `~/Library/Application Support/CodeEdit/editor-restoration.db` | `EditorStateRestoration` | Per-file cursor ranges and scroll offsets |
| Extension election DB | SQLite via GRDB | `~/Library/Preferences/com.apple.LaunchServices/com.apple.LaunchServices.SettingsStore.sql` | `ExtensionDiscovery` | Apple LaunchServices extension approval/election records |
| Source-control tokens | Keychain | Generic password items | `CodeEditKeychain` | Personal access tokens |
| Finder handoff | App-group `UserDefaults` | suite `app.codeedit.CodeEdit.shared` | `FinderSync` / `AppDelegate` | `openInCEFiles`, `enableOpenInCE` |
| Themes | Files | `~/Library/Application Support/CodeEdit/Themes` and bundle `DefaultThemes` | `ThemeModel` | `.cetheme` JSON |
| Recents | External package store | managed by `WelcomeWindow`/`RecentsStore` | `RecentProjectsMenu`, document controller | Recent files/folders |
| Document contents | Filesystem + `NSDocument` | The user's files | `CodeFileDocument` | Actual file bytes |
| Autosave | `NSDocument` mechanism | AppKit-managed | `CodeFileDocument` | Only when auto-save setting is on |

No Core Data, CloudKit, Realm, or iCloud document storage was found.

## JSON settings

Encoder/decoder are `JSONEncoder`/`JSONDecoder` with the default strategies. Saves are atomic
and pretty-printed through `JSONSerialization`.

- Global settings save is throttled to 2 seconds (`Settings.init`).
- Workspace settings save is throttled to 2 seconds (`CEWorkspaceSettings.init`).
- Both decode with `decodeIfPresent` defaults, so unknown keys are ignored and missing keys get
  defaults.

## UserDefaults workspace state

`WorkspaceDocument`:

```swift
private var workspaceState: [String: Any] {
    get { UserDefaults.standard.object(forKey: "workspaceState-\(fileURL?.absoluteString ?? "")") as? [String: Any] ?? [:] }
    set { UserDefaults.standard.set(newValue, forKey: "workspaceState-\(fileURL?.absoluteString ?? "")") }
}
```

Keys (`WorkspaceStateKey`): `utilityAreaCollapsed`, `utilityAreaMaximized`,
`utilityAreaHeight`, `openTabs`, `workspaceWindowSize`, `splitViewWidth`,
`navigatorCollapsed`, `inspectorCollapsed`, `toolbarCollapsed`.

`openTabs` is `Data` containing JSON for `EditorRestorationState(activeEditor, groups)`.
The layout is encoded recursively (`EditorLayout`, `SplitViewData`, `Editor`).

Other `UserDefaults` keys found:
- `recover.workspaces` — written at quit, no reader in this repo.
- `NSQuitAlwaysKeepsWindows` — forced true.
- `includePrereleaseVersions` — Sparkle updater.
- `recentFonts` — font picker.
- `NSWindow Frame ...` — AppKit.
- Various AppKit/SwiftUI internal keys.

## GRDB usage 1: editor state restoration

File: `Features/Editor/Models/Restoration/EditorStateRestoration.swift`.

- `EditorStateRestoration.shared` is optional; failure degrades cursor restoration but does not
  break the app.
- Database: `~/Library/Application Support/CodeEdit/editor-restoration.db`.
- `DatabaseQueue` with default configuration; all reads/writes are synchronous by design.
- Migration `Version 0` creates:

```sql
CREATE TABLE stateRestorationRecord (
    uri TEXT PRIMARY KEY NOT NULL,
    data BLOB NOT NULL
)
```

- `StateRestorationRecord` conforms to `Codable, TableRecord, FetchableRecord, PersistableRecord`.
- `StateRestorationData` is JSON-encoded into the BLOB: cursor positions as `Range<Int>`
  (stored as lower/upper bounds), scroll X/Y.
- `updateRestorationState(for:data:)` upserts; `restorationState(for:)` fetches and decodes.
- On migration/connection failure, it deletes the database and retries once, then logs and
  throws.
- Writes happen from `EditorInstance` when cursor or scroll changes (scroll debounced 0.1 s).
- It is a global shared instance, not per workspace.

## GRDB usage 2: LaunchServices extension elections

File: `Features/Extensions/ExtensionDiscovery.swift`.

- The app opens Apple's LaunchServices SQLite store directly:
  `~/Library/Preferences/com.apple.LaunchServices/com.apple.LaunchServices.SettingsStore.sql`.
- `SettingsStoreRecord` mirrors the `Election` table: `identifier`, `timestamp`, `userElection`.
- `activateDisabledExtensions()` decrements `userElection` for rows whose identifier matches
  `codeedit.extension` and whose election is 2.
- `activateUnapprovedExtensions(with:)` inserts approval rows with `userElection = 1` for
  hard-coded bundle identifiers.
- This is a system database, not app-owned data. It is a notable coupling and a sandboxing
  question (see `16-security-and-entitlements.md`).

## Keychain

`CodeEditKeychain` (`Utils/KeyChain/CodeEditKeychain.swift`) wraps the Security framework:
- Generic password items (`kSecClassGenericPassword`).
- Account key is a prefix + key string.
- Supports string, data and bool values, access options, access groups, deletion and clearing.
- Thread safety via `NSLock`.

Consumers:
- `AccountsSettingsSigninView` stores personal access tokens.
- `FeedbackModel` retrieves the first Git account's token to create GitHub issues.

The key naming is currently provider-independent (`github_<username>_enterprise`), which is a
technical-debt item.

## App-group handoff

`OpenWithCodeEdit` writes to `UserDefaults(suiteName: "app.codeedit.CodeEdit.shared")`, allowed
by both targets' application-group entitlements. The main app polls it every second while running
(`AppDelegate.checkForFilesToOpen`). This is the only IPC between the Finder extension and the app.

## Document persistence

- Actual file content lives on disk and is read/written by `CodeFileDocument`
  (`read(from:ofType:)`, `data(ofType:)`, `save`).
- It preserves the source encoding (`sourceEncoding`) and recreates missing parent directories on save.
- `WorkspaceDocument` writes nothing; its `write(to:ofType:)` is empty.
- `CodeFileDocument.autosavesInPlace` follows the global auto-save setting. When off, a 2-second
  debounced autosave timer is scheduled only for unsaved changes.

## What is not persisted

- Terminal sessions and scrollback are in memory only (`TerminalCache`).
- Running tasks are in memory; they are interrupted on quit.
- Undo stacks live for the workspace session only (`UndoManagerRegistration`).
- Language-server processes are not persisted.
- Command history is the shell's own.
