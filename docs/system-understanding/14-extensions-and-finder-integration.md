# 14 — Extensions and Finder Integration

Status: VERIFIED from source. Actual system approval flows are INFERRED from Apple APIs.

There are two unrelated extension mechanisms.

## 1. Finder Sync extension (`OpenWithCodeEdit`)

Target: `OpenWithCodeEdit.appex`, product type `com.apple.product-type.app-extension`,
embedded in `CodeEdit.app/Contents/PlugIns`.

`OpenWithCodeEdit/Info.plist` declares:

```xml
<key>NSExtension</key>
<dict>
  <key>NSExtensionPointIdentifier</key>
  <string>com.apple.FinderSync</string>
  <key>NSExtensionPrincipalClass</key>
  <string>$(PRODUCT_MODULE_NAME).CEOpenWith</string>
</dict>
<key>LSUIElement</key><true/>
```

`OpenWithCodeEdit/FinderSync.swift`:

```swift
class CEOpenWith: FIFinderSync
```

- `init` sets `FIFinderSyncController.default().directoryURLs` to all mounted volumes and adds newly mounted volumes via `NSWorkspace.didMountNotification`.
- `menu(for:)` returns an "Open in CodeEdit" item when the shared default `enableOpenInCE` is true.
- `openInCodeEditAction`:
  1. Gets selected item URLs from `FIFinderSyncController`.
  2. Joins their paths with `;` into a string.
  3. Writes the string to app-group `UserDefaults` suite `app.codeedit.CodeEdit.shared`, key `openInCEFiles`.
  4. Finds the app by bundle id `app.codeedit.CodeEdit` and opens it with `NSWorkspace`.
- There is no XPC. Handoff is through shared defaults.

Main-app side (`AppDelegate.checkForFilesToOpen`):
- Opens the shared defaults suite.
- Registers `enableOpenInCE = true`.
- Reads `openInCEFiles`, splits on `;`, and reopens each path as a document.
- Removes the key.
- Repeats every 1 second.

Entitlements:
- Extension: `com.apple.security.application-groups` = `app.codeedit.CodeEdit.shared` and `$(TeamIdentifierPrefix)`.
- Main app: sandbox, user-selected read/write, bookmarks, network client, the same app groups.

The extension has no sandbox key of its own in `OpenWithCodeEdit.entitlements`; it inherits the containing app's sandbox in practice. This is INFERRED from how app extensions are embedded and signed.

## 2. CodeEdit extensions (ExtensionKit)

### Extension point

The app declares a custom extension point in
`CodeEdit/Features/Extensions/codeedit.extension.appextensionpoint`:

```xml
<key>codeedit.extension</key>
<dict><key>EXPresentsUserInterface</key><true/></dict>
```

`ExtensionDiscovery.endPointIdentifier = "codeedit.extension"`.

### Discovery

`ExtensionDiscovery` (`ObservableObject`, shared):

- Uses `AppExtensionIdentity.matching(appExtensionPointIDs:)` from `ExtensionFoundation`.
- Iterates asynchronous identity updates and rebuilds `extensions`.
- Observes `AppExtensionIdentity.availabilityUpdates`.
- If extensions are disabled, it attempts to auto-activate them by writing to the LaunchServices election SQLite database (see `12-data-and-persistence.md`). It also auto-approves hard-coded test identifiers. This is INFERRED to be a development convenience.
- Debug extensions are killed and restarted on discovery updates.

`ExtensionManager` simply mirrors `ExtensionDiscovery.shared.$extensions`.

### Extension process and XPC

`ExtensionInfo.init(endpoint:)`:
1. `AppExtensionProcess(configuration:)` launches/attaches to the extension process.
2. `process.makeXPCConnection()`.
3. Sets the remote interface to `XPCWrappable` (from `CodeEditKit`).
4. Queries pid, debug state, available features and bundle URL over XPC.

`CodeEditKit` (`/tmp/opencode/deps/CodeEditKit`, pinned `ad28213`) defines:
- `CodeEditExtension: AppExtension` with `description`, `entitlements`, a SwiftUI-like `Body` of `AppExtensionScene`, and an extension configuration.
- `XPCWrappable` Objective-C protocol: `getExtensionURL`, `getExtensionKinds`,
  `getExtensionProcessIdentifier`, `doAction`, `isDebug`.
- `XPCWrapper` implements it around the extension object.
- `ExtensionKind` describes settings/sidebar features.
- `SidebarExtension`/`SettingsExtension` builders produce navigator, inspector and settings scenes.
- `Entitlement` enum: `.workspace`, `.currentfile`.

### Hosting extension UI

`ExtensionSceneView` is an `NSViewControllerRepresentable` around `EXHostViewController`:
- Configuration is `(appExtensionIdentity, sceneID)`.
- The coordinator is an `EXHostViewControllerDelegate` and `EnvironmentPublisherObjc`.
- On activation it creates an XPC connection, exports the coordinator, resumes, and publishes the environment.
- The app environment (`_CEEnvironment`) is JSON-encoded and pushed to the extension.
- Extension callbacks such as `openWindow(id)` are decoded and dispatched on the main queue.

### Where extension UI appears

`NavigatorTab.uiExtension(endpoint:data:)` and `InspectorTab.uiExtension(endpoint:data:)` render
`ExtensionSceneView`. Their titles/icons come from `ResolvedSidebar.SidebarStore`. Extension tabs
are appended to the normal Project/Source Control/Search and File/History lists.

`SettingsExtension` content participates in the settings extension surface defined by
`CodeEditKit`; the local Settings UI also has an extension-related page
(`Features/Settings/Pages/Extensions`).

### Lifecycle and security

- The extension process lifecycle is managed by the system (`ExtensionFoundation`), not by the app. The app can kill a debug extension to restart it.
- Extensions run out of process and communicate over XPC. UI is hosted in the app's window by `EXHostViewController`.
- Extension entitlements are declared by the extension itself via `CodeEditKit.Entitlement`; the app-side enforcement of those entitlements was not fully traced. Marked UNKNOWN.
- The app group is used by the Finder extension, not by ExtensionKit extensions in the inspected code.

## Extension manager UI

`ExtensionManagerWindow` is a SwiftUI `Window` scene (id `extensions`):
- `NavigationSplitView` with `ExtensionsListView` and `ExtensionDetailView`.
- `ExtensionActivatorView` is a popover for activating extensions.
- `ExtensionDetailView` shows metadata and available features.

## Summary

| Mechanism | Transport | Host | Purpose |
|---|---|---|---|
| Finder Sync | App-group UserDefaults + `NSWorkspace.open` | macOS Finder | "Open in CodeEdit" context menu |
| ExtensionKit extensions | XPC + `EXHostViewController` | Extension process | Add navigator/inspector/settings UI |

No direct Finder-to-workspace IPC exists. The Finder extension only hands file paths to the app, which then goes through the normal document-opening pipeline.
