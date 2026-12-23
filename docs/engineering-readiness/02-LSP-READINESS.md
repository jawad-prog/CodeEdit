# 02 — LSP Readiness

Status: source-validated against HEAD `fa2aebd8`. Existing tests are named. No runtime test was executed.

## Architecture validated

```mermaid
flowchart TD
    CFD[CodeFileDocument NSDocument]
    N1[didOpenNotification]
    N2[didCloseNotification]
    SVC[LSPService @MainActor singleton]
    KEY[ClientKey languageId + workspacePath]
    CFG[languageConfigs from developerSettings.lspBinaries]
    SRV[LanguageServer of CodeFileDocument]
    INIT[InitializingServer LanguageClient]
    CONN[JSONRPCServerConnection]
    CH[DataChannel.localProcessChannel]
    PROC[language server process]
    MAP[LanguageServerFileMap weak documents + versions]
    CACHE[LSPCache NSCache]
    LOG[LanguageServerLogContainer]
    OUT[UtilityAreaOutputSourcePicker]
    CC[LSPContentCoordinator]
    STP[SemanticTokenHighlightProvider]
    STS[SemanticTokenStorage]
    STM[SemanticTokenMap]

    CFD --> N1 --> SVC
    CFD --> N2 --> SVC
    SVC --> KEY
    SVC --> CFG
    SVC --> SRV
    SRV --> INIT --> CONN --> CH --> PROC
    SRV --> MAP
    SRV --> CACHE
    SRV --> LOG --> OUT
    SRV --> STP
    STP --> STS
    STP --> STM
    CC --> SRV
    CFD --> CC
```

Evidence: `Features/LSP/Service/LSPService.swift`, `Features/LSP/LanguageServer/LanguageServer.swift`,
`Features/LSP/LanguageServer/LanguageServerFileMap.swift`,
`Features/LSP/Features/DocumentSync/LSPContentCoordinator.swift`,
`Features/LSP/Features/SemanticTokens/*`.

## Capability classification

| Capability | Evidence | Consumer / UI | Classification |
|---|---|---|---|
| App-level LSP client creation | `LSPService.startServer`, `LanguageServer.createServer` | `LSPService.openDocument` | **Fully integrated** when a binary is configured |
| Executable resolution from registry | `RegistryManager.installPackage` stores `installedLanguageServers`; `LSPService` reads only `lspBinaries` | none | **Broken** |
| Executable resolution from developer settings | `LSPService.init` lines 124-140 | settings UI | **Partially integrated**: works, but only at launch, no args/env, no validation |
| Client isolation by language + workspace | `ClientKey`, `languageClients` dictionary | all LSP operations | **Fully integrated** structurally |
| Duplicate-client prevention under concurrency | `openDocument` awaits `startServer` with no in-flight guard | none | **Broken / race suspected** |
| Document open/change/close sync | `LanguageServer+DocumentSync.swift`, `LSPContentCoordinator.swift` | editor text view | **Fully integrated**; unit/integration tests exist |
| Full vs incremental sync negotiation | `resolveDocumentSyncKind`, `resolveOpenCloseSupport` | server capabilities | **Fully integrated** |
| Version tracking | `LanguageServerFileMap` | document sync | **Fully integrated** for incremental sync |
| Semantic token highlighting | `SemanticTokenHighlightProvider`, `SemanticTokenMap`, `SemanticTokenStorage` | `CodeFileView` highlight providers | **Fully integrated**; map/storage tests exist |
| Completion | `LanguageServer+Completion.swift`, `LSPCompletionItemsUtil` | none | **Protocol implementation only; UI missing** |
| Completion provider wiring | `CodeFileView` passes no `completionDelegate` | none | **UI missing / not wired** |
| Hover | `LanguageServer+Hover.swift` | none | **Protocol implementation only; UI missing** |
| Go to definition | `LanguageServer+Definition.swift` | none | **Protocol implementation only; UI missing** |
| Declaration / type definition / implementation | corresponding capability files | none | **Protocol implementation only; UI missing** |
| References | `LanguageServer+References.swift` | none | **Protocol implementation only; UI missing** |
| Rename / prepare rename | `LanguageServer+Rename.swift` | none | **Protocol implementation only; UI missing** |
| Formatting (document/range/on-type) | `LanguageServer+Formatting.swift` | none | **Protocol implementation only; UI missing** |
| Pull diagnostics | `LanguageServer+Diagnostics.swift` | none | **Protocol implementation only; UI missing** |
| Push diagnostics | `textDocument/publishDiagnostics` is commented out in `LSPService+Events` | none | **Stubbed** |
| Document symbols | `LanguageServer+DocumentSymbol.swift` | none | **Protocol implementation only; UI missing** |
| Folding ranges | `LanguageServer+FoldingRange.swift` | editor folding uses indentation, not LSP | **Protocol implementation only; UI missing** |
| Signature help | `LanguageServer+SignatureHelp.swift` | none | **Protocol implementation only; UI missing** |
| Inlay hints | `LanguageServer+InlayHint.swift` | none | **Protocol implementation only; UI missing** |
| Selection ranges | `LanguageServer+SelectionRange.swift` | none | **Protocol implementation only; UI missing** |
| Document highlight | `LanguageServer+DocumentHighlight.swift` | none | **Protocol implementation only; UI missing** |
| Document color / color presentation | `LanguageServer+DocumentColor.swift`, `+ColorPresentation.swift` | none | **Protocol implementation only; UI missing** |
| Document links | `LanguageServer+DocumentLink.swift` | none | **Protocol implementation only; UI missing** |
| Call hierarchy | `LanguageServer+CallHierarchy.swift` | none | **Protocol implementation only; UI missing** |
| Server-originated requests | `LSPService+Events.handleRequest` | none | **Stubbed** |
| Server notifications | `LSPService+Events.handleNotification` | log only for `windowLogMessage` | **Partially integrated / stubbed** |
| Request cancellation | no app-level cancellation or timeout in capability methods | none | **Unknown / partially integrated** |
| Shutdown per workspace | `LSPService.closeWorkspace` | `CodeEditDocumentController.removeDocument` | **Partially integrated**: async task, no timeout, event tasks not canceled |
| Shutdown at quit | `AppDelegate.terminateLanguageServers` with 2s timeout then SIGKILL | app lifecycle | **Fully integrated** with caveats |
| Language server logs | `LanguageServerLogContainer` | utility output picker | **Fully integrated** |
| Error surfacing to user | errors are logged; install notification is disabled | none | **Partially integrated** |

## Product statement

An LSP method existing in `Capabilities/` does **not** mean the feature works for the user.
In this checkout, only document synchronization and semantic highlighting reach the editor UI.
The rest require an editor command, a UI surface, and a request/response consumer.

## Lifecycle validated in source

1. `CodeFileDocument.read` posts `didOpen`.
2. `LSPService.openDocument` finds the workspace, maps `CodeLanguage` to a `LanguageIdentifier`,
   finds or starts a `LanguageServer`, then calls `openDocument` on it.
3. `LanguageServer.createServer` spawns the configured binary with
   `Process.ExecutionParameters`, wraps the data channel in `JSONRPCServerConnection` and
   `InitializingServer`, and awaits `initializeIfNeeded`.
4. `LanguageServer.openDocument` registers the document in the file map, sends
   `textDocument/didOpen`, and installs `LSPContentCoordinator` plus
   `SemanticTokenHighlightProvider` on the document.
5. Edits are batched every 250 ms and sent as `didChange`.
6. `CodeFileDocument.close` posts `didClose`; `LSPService` finds the client tracking that URI and
   sends `textDocument/didClose`.
7. Workspace removal calls `closeWorkspace`; app quit calls `stopAllServers` with a timeout.

## Defects and gaps

### LSP-01 Registry/runtime disconnect

`RegistryManager` installs packages and records `SettingsData.InstalledLanguageServer`
(`packageName`, `isEnabled`, `version`). That type has no executable path.
`PackageManagerProtocol.getBinaryPath(for:)` exists on each installer but is never called
outside its own definition. `LSPService` reads only `developerSettings.lspBinaries`.
Affects every installation method. See `05-LANGUAGE-SERVER-INSTALLATION.md`.

### LSP-02 Binary configuration is captured once

`languageConfigs` is filled in `LSPService.init`. Changing developer settings during a session
does not update it. A restart is required. No observer or task is registered.

### LSP-03 Duplicate client start race

`openDocument` is `@MainActor` but awaits `startServer`. During that await another document can
enter with the same `ClientKey`, see no client, and start a second process. The dictionary
assignment keeps one; the other process can leak.

### LSP-04 Shutdown race and incomplete cleanup

`closeWorkspace` launches a `Task` and returns immediately. It awaits each server's
`shutdown()` sequentially with no timeout, then removes clients. It does not cancel
`eventListeningTasks` for those keys. A slow server can leave the task suspended while the app
continues.

### LSP-05 Silent start failure

If `binaryNotFound` or process spawn fails, `openDocument` logs and returns. The install
notification helper is currently a no-op (`notifyToInstallLanguageServer` returns early).
The user sees no error and no LSP features.

### LSP-06 Duplicate `didOpen` on external file reload

`CodeFileDocument.read(from data:)` posts `didOpenNotification` on every read, including
`presentedItemDidChange` reloads. `LSPService.openDocument` sends `textDocument/didOpen`
again without a preceding `didClose`. LSP expects open once per URI. Server behavior is
server-specific; this is a protocol correctness issue.

### LSP-07 Weak document tracking leaves stale entries

`LanguageServerFileMap` stores documents weakly but keeps version data in a dictionary keyed by
URI. If a document deallocates without `closeDocument`, the version entry remains. No cleanup
sweep was found.

### LSP-08 No cancellation or timeouts

Capability request methods simply await `InitializingServer`. The app does not create
`CancellationToken`s, cancel pending requests on tab close, or time out. Task cancellation may
propagate through Swift concurrency, but that is not verified for the LanguageClient stack.

### LSP-09 Server requests unsupported

`handleRequest` has no active cases. Workspace configuration, workspace folders, apply-edit,
register/unregister capabilities, refresh requests and show-message requests are dropped.

### LSP-10 Push diagnostics dropped

`textDocument/publishDiagnostics` is not handled, so servers that push diagnostics have no
delivery path. Pull diagnostics have a request method but no consumer.

## What existing tests prove

- `CodeEditTests/Features/LSP/LanguageServer+CodeFileDocument.swift`
  - open triggers initialize + didOpen;
  - close triggers didClose;
  - full-sync edits produce one aggregated change;
  - incremental-sync edits produce three change events.
- `LanguageServer+DocumentObjects.swift`: opening installs document objects; closing clears them.
- `SemanticTokenMapTests`: legend option A/B decoding.
- `SemanticTokenStorageTests`: storage and delta behavior.

They do **not** prove server process startup, registry wiring, concurrency, shutdown, error
surfacing, or any capability UI.

## Recommendations (not implemented)

1. Establish one authoritative server catalog: registry items + manual overrides, with a
   resolved executable path per installed server.
2. Guard server creation with an in-flight task map keyed by `ClientKey`.
3. Serialize workspace shutdown and cancel event tasks; add a timeout.
4. Surface LSP startup failures through the notification system.
5. Send `didClose` before re-`didOpen` on reload.
6. Add UI features one at a time, starting with completion and hover, each with a delegate and a
   request consumer.
7. Handle server-originated requests and diagnostics.

## Runtime validation needed

All of the above is static. macOS is required for:
- spawning a real language server;
- observing the duplicate-start race;
- verifying shutdown and process cleanup;
- verifying semantic token rendering;
- verifying completion/hover UI once implemented.

Procedure: `10-MACOS-VALIDATION-RUNBOOK.md`.
