# 20 — Known Issues and Technical Debt

Status: VERIFIED for each code reference. Severity and runtime impact are assessments (INFERRED where no execution was possible).

Priorities: **P1** = user-visible or unsafe, **P2** = integration/architecture debt, **P3** = cleanup.

## P1

### TD-1: LSP is wired only for semantic highlighting

- `Features/LSP/LanguageServer/Capabilities/` has request methods for completion, hover,
  definition, references, rename, formatting, diagnostics, folding, symbols, signature help,
  inlay hints and more.
- The only consumer outside that directory is `SemanticTokenHighlightProvider`
  (semantic tokens). `CodeFileView.swift` passes no `completionDelegate` or
  `jumpToDefinitionDelegate` to `SourceEditor`.
- `LSPService+Events.swift` has stub request handling and handles only `windowLogMessage`
  notifications; diagnostics notifications are commented out.

Impact: code intelligence beyond coloring is effectively unavailable in the UI, despite a large
API surface. Severity: high for product expectations.

### TD-2: Installed language servers are not connected to the running LSP service

`RegistryManager` installs servers into
`~/Library/Application Support/CodeEdit/Language Servers` and records them in
`LanguageServerSettings.installedLanguageServers`. `LSPService.init` builds `languageConfigs`
only from `developerSettings.lspBinaries`. No code copies one into the other.

Impact: installing a server in Settings does not make it start. Users must manually configure a
binary path. Severity: high.

### TD-3: Shell-command construction for Git

Examples:
- `GitClient.generateCommand`: `cd "\(directoryURL...)";git \(command)` where the path is only
  quote-escaped, not `$`/backtick-escaped.
- `branch -d \(branch.name)`, `branch -m \(oldName) \(newName)`, `remote add \(name) \(location)`.
- `restore '\(file.path)'` and `add '\(path)'` do not escape embedded single quotes.

Impact: repository-controlled names or unusual paths can alter shell commands. Severity:
medium-high; see SEC-1 in `16-security-and-entitlements.md`.

### TD-4: Open-file routing skips the completion handler

`CodeEditDocumentController.openDocument(withContentsOf:display:completionHandler:)` returns
early when `openFileInExistingWorkspace(url:)` succeeds, without calling `completionHandler`.
Callers that rely on the callback (for example to dismiss a window or set cursor position) get no
notification.

Impact: subtle hangs or missing UI updates when opening a file inside an existing workspace.
Severity: medium.

### TD-5: Regex option overwritten in workspace replace

`WorkspaceDocument+FindAndReplace.replaceRange`:

```swift
var replaceOptions = NSString.CompareOptions()
if selectedMode.second == .RegularExpression { replaceOptions = [.regularExpression] }
if !caseSensitive { replaceOptions = [.caseInsensitive] }
```

The second assignment replaces the first, so case-insensitive regex replacement loses
`.regularExpression`.

Severity: medium.

### TD-6: `@Environment(\.openWindow)` outside SwiftUI view context

`AppDelegate` and `CodeEditDocumentController` are not SwiftUI views, yet both declare
`@Environment(\.openWindow)`. Environment values are installed by the view hierarchy; outside it
the property reads its default value. `LSPService` has an explicit comment about exactly this
problem. Whether these particular calls work is INFERRED to be unreliable.

Affected: `AppDelegate.handleOpen()` / `openWelcome` / `openAbout`,
`CodeEditDocumentController.removeDocument` (welcome window after last close).

Severity: medium.

## P2

### TD-7: Multiple `SoftwareUpdater` instances

`CodeEditApp` creates one, `AppDelegate` creates one, and `SettingsWindow` creates another.
Each wraps `SPUStandardUpdaterController(startingUpdater: true, ...)`. Sparkle normally expects
a single updater instance. This is INFERRED to be a lifecycle/behavior risk; no runtime test was
performed.

### TD-8: Global `TerminalCache` is never cleared on workspace close

`TerminalCache.shared` maps UUIDs to terminal views. `WorkspaceDocument.close()` nils the utility
area model, but no code clears all cached terminals. Shell processes may outlive the workspace
until views deallocate. INFERRED leak.

### TD-9: SwiftTerm pinned to a branch

`Package.resolved` pins `thecoolwinter/SwiftTerm` branch `codeedit` at a revision. Branch pins are
not reproducible by semantic version and can drift if resolved again. Severity: supply-chain /
reproducibility.

### TD-10: Hardened Runtime exceptions

`RUNTIME_EXCEPTION_ALLOW_JIT = YES` and
`RUNTIME_EXCEPTION_DISABLE_LIBRARY_VALIDATION = YES` weaken hardened runtime. This may be needed
for language servers or SwiftTerm, but the reason is not documented in the repo.

### TD-11: Keychain key is provider-independent

`AccountsSettingsSigninView` always writes `github_<username>_enterprise`, even for GitLab or
Bitbucket. Tokens can collide or be read for the wrong provider.

### TD-12: Bookmark entitlement without bookmark code

`com.apple.security.files.bookmarks.app-scope` is enabled but no security-scoped bookmark code
exists. Either the entitlement is unnecessary or persisted workspace access is incomplete.

### TD-13: Workspace close and LSP shutdown ordering

`LSPService.closeWorkspace` is documented as synchronous to allow fast workspace close, but it
spawns a `Task` and returns immediately. `CodeEditDocumentController.removeDocument` calls it
after `super.removeDocument`. Shutdown can race with app termination.

### TD-14: `closeWorkspace` shutdown does not remove event-listening tasks

`closeWorkspace` removes clients but does not cancel `eventListeningTasks` for those keys
(only `stopAllServers` does). Detached event tasks can remain until the client deallocates.

### TD-15: No per-workspace editor settings

`CEWorkspaceSettingsData` contains only project metadata and tasks. Editor preferences are
global, with per-document overrides on `CodeFileDocument`. Projects cannot carry their own
editor configuration.

### TD-16: Search replacement does not refresh open documents

Workspace find-and-replace writes files directly. Open `CodeFileDocument`s are only updated if
the `NSFilePresenter` path notices the change. This is INFERRED to be inconsistent and may
overwrite unsaved editor content.

## P3

### TD-17: Stale DocC references

`Documentation.docc` references `FolderMonitor`, `CommandPaletteView`, `JumpBarView`,
`TabBarView` and other removed/renamed types.

### TD-18: Wrong documentation paths

`SettingsData.swift` says settings are in `preference.json`; the implementation uses
`settings.json`. Several older comments refer to `CodeEditModules`, a pre-monorepo layout.

### TD-19: Write-only `recover.workspaces` key

`AppDelegate.applicationShouldTerminate` writes workspace paths to `recover.workspaces`, but no
reader exists in this repository.

### TD-20 (minor): Unused editor state

`CodeFileView` declares both `@State private var treeSitterClient` and
`@State private var treeSitter`; only `treeSitter` is used. `cancellables` is a value-type set in
a transient View struct, which is questionable for retaining Combine subscriptions (INFERRED).

### TD-21: Log message says "Failed to close document" when opening

`LSPService.openDocument` error path logs "Failed to close document" (copy/paste).

### TD-22: Test skips and gaps

Snapshot suites and `RegistryTests` are skipped. Two task signal tests are disabled with
"Not sure why but tasks run in shells seem to never receive signals." Lifecycle, settings,
persistence, Git, extensions and LSP service lifecycle have little or no coverage.

### TD-23: `CodeEditUI` is not a framework

The brief describes a reusable UI framework, but `CodeEditUI/` has one file and the reusable
components live inside the app target. There is no module boundary.

### TD-24: `CodeEditCLI` is absent

No CodeEditCLI target, package or reference exists in this repository.

### TD-25: Hard-coded extension test identifiers

`ExtensionDiscovery.activateUnapprovedExtensions` contains hard-coded bundle/team identifiers
for a test extension. This is a development artifact.

### TD-26: Info.plist and build-setting duplication

Version values exist in `Info.plist`, `CURRENT_PROJECT_VERSION`, and CI `agvtool` steps. The
`MARKETING_VERSION` setting is the literal "Change in Info.plist".

## Summary table

| ID | Area | Severity | State |
|---|---|---|---|
| TD-1 | LSP UI | P1 | Verified |
| TD-2 | LSP install/start | P1 | Verified |
| TD-3 | Shell injection | P1 | Verified surface |
| TD-4 | Document open callback | P1 | Verified |
| TD-5 | Find/replace regex | P1 | Verified |
| TD-6 | openWindow environment | P1 | Inferred |
| TD-7 | Sparkle instances | P2 | Inferred |
| TD-8 | Terminal cache | P2 | Inferred |
| TD-9 | SwiftTerm branch pin | P2 | Verified |
| TD-10 | Hardened runtime exceptions | P2 | Verified |
| TD-11 | Keychain key | P2 | Verified |
| TD-12 | Bookmark entitlement | P2 | Verified |
| TD-13 | LSP close ordering | P2 | Verified code |
| TD-14 | LSP event task cleanup | P2 | Verified |
| TD-15 | No workspace editor settings | P2 | Verified |
| TD-16 | Replace vs open docs | P2 | Inferred |
| TD-17..26 | Cleanup/documentation | P3 | Verified |

No fixes were applied. This list is for the handover phase.
