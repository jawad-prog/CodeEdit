# 13 — macOS System Integration

Status: VERIFIED from source and project files.

## Integration points

| macOS facility | Use in CodeEdit | Evidence |
|---|---|---|
| `NSDocument` / `NSDocumentController` | Workspace and file documents, restoration, save prompts | `WorkspaceDocument.swift`, `CodeFileDocument.swift`, `CodeEditDocumentController.swift` |
| `NSApplicationDelegate` | Launch, open URLs, terminate | `AppDelegate.swift` |
| SwiftUI `App` and `Scene` | Welcome, About, Extensions, Settings windows | `CodeEditApp.swift`, `SceneID.swift` |
| `NSWindowController` / `NSWindow` | Workspace windows, child panels, sheets | `CodeEditWindowController.swift` |
| `NSSplitViewController` | Navigator / editor / inspector shell | `CodeEditSplitViewController.swift` |
| `NSToolbar` / `NSToolbarDelegate` | Branch picker, tasks, activity, notifications, sidebar toggles | `CodeEditWindowController+Toolbar.swift` |
| `NSOutlineView` | Project navigator tree | `ProjectNavigatorViewController.swift` |
| `NSMenu` | Context menus and main menu | `ProjectNavigatorMenu.swift`, `WindowCommands/*` |
| `NSOpenPanel` / `NSSavePanel` | Open workspace/file, new document | `CodeEditDocumentController.swift` |
| Document types / Uniform Type Identifiers | File associations, folder-as-workspace | `Info.plist`, `URL+ResouceValues.swift` |
| URL scheme `codeedit` | Open file at line/column | `Info.plist`, `AppDelegate.application(_:open:)` |
| Finder Sync extension | "Open in CodeEdit" Finder menu | `OpenWithCodeEdit/FinderSync.swift` |
| App Groups | Finder extension ↔ main app handoff | Both `.entitlements` files |
| FSEvents | Workspace tree and Git status refresh | `DirectoryEventStream.swift` |
| `NSFilePresenter` | Reload externally changed open documents | `CodeFileDocument.presentedItemDidChange` |
| QuickLook (`QLPreviewView`) | Preview non-text files | `AnyFileView.swift` |
| PDFKit / AVKit / SwiftUI images | PDF, audio/video, image viewers | `PDFFileView.swift`, `ImageFileView.swift`, `NonTextFileView.swift` |
| Security framework | Keychain token storage | `CodeEditKeychain.swift` |
| UserNotifications | System notifications when app inactive | `NotificationManager+System.swift` |
| `NSWorkspace` | Show in Finder, open external editor | `CEWorkspaceFile.showInFinder`, `openWithExternalEditor` |
| Search Kit (`SKIndex`) | Workspace search index | `SearchIndexer.swift` |
| Sparkle | Auto-updates | `SoftwareUpdater.swift` |
| `ExtensionKit` / `ExtensionFoundation` | Extension discovery and hosting | `ExtensionDiscovery.swift`, `ExtensionSceneView.swift` |
| App Sandbox / Hardened Runtime | Distribution security | entitlements, build settings |

## Document model

`CodeEdit/Info.plist` declares many file types, all mapping to `CodeFileDocument`, and one folder type mapping to `WorkspaceDocument`:

```xml
<key>LSItemContentTypes</key>
<array><string>public.folder</string></array>
<key>NSDocumentClass</key>
<string>WorkspaceDocument</string>
```

This is why opening a folder creates a workspace rather than a file document. The file list includes source and text extensions (C, C++, Swift, Python, Ruby, JSON, YAML, Markdown, shell scripts, and many more) plus a generic `public.source-code` / `public.item` entry.

The URL scheme is declared as:

```xml
<key>CFBundleURLSchemes</key>
<array><string>codeedit</string></array>
```

`AppDelegate.application(_:open:)` parses `{filepath}:{line}:{column}` from the URL path and passes an initial cursor position through `CodeFileDocument.OpenOptions`.

## Window and menu integration

- The workspace root is AppKit, not a SwiftUI `WindowGroup`, because SwiftUI could not reproduce the AppKit navigator/inspector toolbar and split behavior (source comment).
- The toolbar uses `NSTrackingSeparatorToolbarItem` bound to the split view dividers, so the toolbar sections align with the sidebar/editor/inspector layout.
- On macOS 26 the toolbar style is `.automatic` with centered activity/notification items; earlier systems use `.unifiedCompact`.
- The main menu is SwiftUI `Commands` (`CodeEditCommands`) attached at the app scene level.
- `NSMenuItem` is swizzled to support alternate menu items, rebuild "Open Recent", and hide SwiftUI's generated window menu entries.
- `NSSplitViewItem.canCollapse` is swizzled to `false` in the Settings window.

## Sandbox and file access

- App Sandbox is enabled (`ENABLE_APP_SANDBOX = YES`, `com.apple.security.app-sandbox`).
- Entitlements: user-selected read/write, app-scoped bookmarks, network client, app groups.
- No code was found that creates or resolves security-scoped bookmarks, despite the bookmark entitlement. Access depends on user-selected URLs and any AppKit-provided persistence.
- The app executes child processes (shell, git, language servers) from inside the sandbox.

## Background and lifecycle behavior

- `applicationShouldTerminateAfterLastWindowClosed` returns `false`.
- Window restoration is enabled by forcing `NSQuitAlwaysKeepsWindows`.
- Language servers get a 2-second shutdown grace period at quit.
- Running tasks receive `SIGINT` at quit.
- `applicationSupportsSecureRestorableState` returns `true`.

## Extensions

See `14-extensions-and-finder-integration.md`. In short: Finder Sync is a classic `NSExtension` (`com.apple.FinderSync`), while CodeEdit extensions use the newer `ExtensionKit`/`ExtensionFoundation` model with the custom `codeedit.extension` extension point and XPC-hosted SwiftUI scenes.

## Not found

- No macOS Services menu provider.
- No App Intents/Shortcuts integration.
- No Spotlight importer.
- No Touch Bar support.
- No iCloud/CloudKit sync.
- No AppleScript support.
- No credential-provider or network-extension integration.
