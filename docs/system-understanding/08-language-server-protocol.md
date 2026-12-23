# 08 — Language Server Protocol

Status: VERIFIED for app code. Transport internals of `LanguageClient` are INFERRED from the
APIs used and documented by that package; only its public surface is visible here.

## Component map

```mermaid
flowchart TD
    CFD[CodeFileDocument didOpen/didClose notifications]
    LSPS[LSPService singleton @MainActor]
    LS[LanguageServer of CodeFileDocument]
    IS[InitializingServer LanguageClient]
    JRPC[JSONRPCServerConnection]
    DC[DataChannel.localProcessChannel]
    PROC[Language server process]
    MAP[LanguageServerFileMap]
    CC[LSPContentCoordinator]
    STP[SemanticTokenHighlightProvider]
    STS[SemanticTokenStorage]
    STM[SemanticTokenMap]
    CACHE[LSPCache]
    LOG[LanguageServerLogContainer]
    REG[RegistryManager]

    CFD --> LSPS
    LSPS --> LS
    LS --> IS
    IS --> JRPC
    JRPC --> DC
    DC --> PROC
    LS --> MAP
    LS --> STP
    LS --> STM
    LS --> CACHE
    LS --> LOG
    CC --> LS
    STP --> LS
    STP --> STS
    STP --> STM
    REG -. installs binaries .-> PROC
    LSPS -. binary path .-> REG
```

## `LSPService`

File: `CodeEdit/Features/LSP/Service/LSPService.swift`.

- `@MainActor final class LSPService: ObservableObject`.
- Registered once in `CodeEditApp.init`: `ServiceContainer.register(LSPService())`.
- Resolved through `@Service`/`@LazyService` property wrappers.
- Key type:

```swift
struct ClientKey: Hashable, Equatable {
    let languageId: LanguageIdentifier
    let workspacePath: String
}
```

State:
- `@Published var languageClients: [ClientKey: LanguageServer<CodeFileDocument>]`
- `var languageConfigs: [LanguageIdentifier: LanguageServerBinary]`
- `var eventListeningTasks: [ClientKey: Task<Void, Never>]`

`languageConfigs` is populated in `init` only from
`@AppSettings(\.developerSettings.lspBinaries)`, a `[String: String]` mapping language id to
executable path. Each gets empty arguments and the current process environment. The registry's
installed servers do not appear here (see "Registry" below).

`init` also registers observers for:
- `CodeFileDocument.didOpenNotification` → `openDocument(document)`
- `CodeFileDocument.didCloseNotification` → `closeDocument(url)`

Document operations:
- `openDocument(_:)` finds the containing `WorkspaceDocument` via `URL.findWorkspace()`, derives
  the LSP language from `CodeLanguage.lspLanguage`, reuses or starts a server keyed by
  `(language, workspacePath)`, then calls `LanguageServer.openDocument`.
- `closeDocument(_:)` finds the client that tracks the URI and sends `didClose`.
- `closeWorkspace(_ path:)` shuts down every client for that workspace and removes them from the
  dictionary. It is called by `CodeEditDocumentController.removeDocument`.

## `LanguageServer<DocumentType>`

File: `Features/LSP/LanguageServer/LanguageServer.swift`.

Holds:
- `languageId: LanguageIdentifier`
- `binary: LanguageServerBinary` (`execPath`, `args`, `env`)
- `lspCache: LSPCache`
- `openFiles: LanguageServerFileMap<DocumentType>`
- `highlightMap: SemanticTokenMap?`
- `serverCapabilities: ServerCapabilities`
- `logContainer: LanguageServerLogContainer`
- `lspInstance: InitializingServer` (private set)
- `rootPath: URL`, `pid: pid_t`

### Server startup

`LanguageServer.createServer(for:with:workspacePath:)`:

1. Build `Process.ExecutionParameters(path: binary.execPath, arguments: binary.args,
   environment: binary.env)`.
2. Create a `LanguageServerLogContainer`.
3. `makeLocalServerConnection` calls `DataChannel.localProcessChannel(parameters:terminationHandler:)`
   from `LanguageClient`, then wraps it in `JSONRPCServerConnection`.
4. Wrap the connection in `InitializingServer(server:initializeParamsProvider:)`.
5. `initializeIfNeeded()` performs the LSP `initialize` handshake and returns the server's
   capabilities.
6. Store pid, root path, capabilities, binary and log container.

The transport is therefore a locally spawned process with JSON-RPC over the data channel
(stdio-style), not a socket server. `JSONRPC` handles message framing through `LanguageClient`.

### Initialize parameters

`getInitParams(workspacePath:)` sends:

- `rootUri = "file://" + workspacePath`
- `processId = nil`, `rootPath = nil`, `workspaceFolders = nil`
- Workspace capabilities:
  - `applyEdit: true`
  - `didChangeConfiguration.dynamicRegistration: true`
  - `didChangeWatchedFiles.dynamicRegistration: true`
  - `symbol.dynamicRegistration: true`
  - `workspaceFolders: true`
  - `configuration: true`
  - file-operation dynamic registration for create/rename/delete (will/did)
- Text document capabilities:
  - completion with snippet support, documentation, tags, insert/replace, resolve support,
    label details
  - completion item kinds `text` and `method`
  - `contextSupport: true`
  - semantic tokens: dynamic registration false, full/range requests `range: false`,
    delta `true`, all token types and modifiers, relative format, overlapping and multiline
    support
- Window capabilities: work-done progress, show message request, show document support.

Note the client advertises more than the app implements.

## Document synchronization

Files:
- `Features/LSP/Features/DocumentSync/LSPContentCoordinator.swift`
- `Features/LSP/LanguageServer/Capabilities/LanguageServer+DocumentSync.swift`

`openDocument`:
- Checks the server's `textDocumentSync` open/close support.
- Registers the document in `LanguageServerFileMap` (weak NSMapTable plus version data).
- Sends `textDocument/didOpen` with language id, version 0 and full text.
- Calls `languageServerObjects.setUp(server:document:)`, which installs the content
  coordinator and semantic token provider on the document.

`documentChanged`:
- Full sync: sends one change event with the entire document.
- Incremental sync: increments the document version and sends each accumulated `DocumentChange`
  with its LSP range.
- No sync: returns.
- Then calls `highlightProvider.documentDidChange()`.

Edits are captured by `LSPContentCoordinator` in `willReplaceContentsIn` (range converted before
the edit) and `didReplaceContentsIn` (text after the edit). They are buffered in an
`AsyncStream` and flushed in 250 ms chunks by a detached task.

`closeDocument` removes the tracking entry, clears document objects and sends
`textDocument/didClose`.

## Semantic tokens

Files:
- `Features/LSP/Features/SemanticTokens/SemanticTokenHighlightProvider.swift`
- `SemanticTokenMap.swift`
- `SemanticTokenStorage/{SemanticTokenStorage, GenericSemanticTokenStorage, SemanticTokenRange}.swift`
- `Capabilities/LanguageServer+SemanticTokens.swift`

Flow:
1. Server capabilities include `semanticTokensProvider`; `LanguageServer.init` builds
   `SemanticTokenMap(semanticCapability:)`.
2. After a document change, `SemanticTokenHighlightProvider.documentDidChange()` requests:
   - full tokens if no data has ever been received;
   - a delta using `lastResultId` if one exists;
   - full tokens otherwise.
3. `LanguageServer.requestSemanticTokens` calls `semanticTokensFull` or
   `semanticTokensFullDelta` on `InitializingServer`.
4. `GenericSemanticTokenStorage` decodes the LSP relative integer array, applies deltas and
   exposes tokens for an LSP range.
5. `SemanticTokenMap.decode(tokens:using:)` converts LSP types/modifiers to editor capture names
   and `HighlightRange`s.
6. `queryHighlightsFor(textView:range:completion:)` clamps results to the requested range and
   returns them to the `Highlighter`.
7. `applyEdit` defers its completion until new tokens arrive, so the editor re-queries
   invalidated indices.

This is the only LSP feature wired into the editor UI.

## LSP event handling

File: `Features/LSP/Service/LSPService+Events.swift`.

- For each client, a detached task consumes `lspInstance.eventSequence`.
- `.request` events go to `handleRequest`, which is a stub: almost every case is commented out
  with a TODO.
- `.notification` events go to `handleNotification`, which only handles `windowLogMessage`
  (appends to the log container). Diagnostics and other notifications are commented out.
- `.error` events are logged.

Consequence: server-initiated requests and most notifications are dropped. Pull diagnostics
would have to be requested by the app, and push diagnostics are not handled.

## Capability API surface

`Features/LSP/LanguageServer/Capabilities/` contains request methods for:

- Call hierarchy (prepare, incoming, outgoing)
- Color presentation, document color
- Completion
- Declaration, definition, type definition, implementation
- Diagnostics (pull)
- Document highlight, document link, document symbol
- Document sync (open/close/change)
- Folding range
- Formatting (document, range, on-type)
- Hover
- Inlay hints (and resolve)
- References
- Rename (prepare and rename)
- Selection range
- Semantic tokens (full and delta)
- Signature help

Most are thin wrappers over `InitializingServer` methods from `LanguageServerProtocol`.

### Implemented vs available

| Layer | State |
|---|---|
| LSP process spawn and initialize | VERIFIED implemented |
| Document open/close/change | VERIFIED implemented |
| Semantic token highlighting | VERIFIED implemented and wired |
| Completion request API | Implemented as a method; no app UI uses it |
| Hover, definition, references, rename, formatting, folding, symbols, signature help, diagnostics, inlay hints | Request methods exist; no app UI wiring found |
| Server-initiated requests/notifications | Mostly NOT IMPLEMENTED (stubs) |
| Push diagnostics display | NOT IMPLEMENTED |
| Completion popup | Package supports it, app does not provide a delegate |

Search evidence: `requestCompletion|requestHover|requestGoToDefinition|...` outside
`Capabilities/` matches only `SemanticTokenHighlightProvider` (semantic tokens) and a doc
comment in `LSPService`.

## Server binary configuration

`SettingsData.DeveloperSettings.lspBinaries: [String: String]` is edited in
`DeveloperSettingsView`. It is the only source used by `LSPService`.

There is no automatic discovery of installed binaries on `PATH`, no per-language argument
configuration, and no environment customization beyond the inherited process environment.

## Registry and installation

Files: `Features/LSP/Registry/**`, UI in `Features/Settings/Pages/Extensions/`.

- `RegistryManager` downloads `registry.json.zip` and `checksums.txt` from the
  `mason-org/mason-registry` GitHub release.
- `RegistryItem` describes a server and parses a package source (`pkg:npm`, `pkg:cargo`,
  `pkg:pypi`, `pkg:gem`, `pkg:golang`, `pkg:github`) into an `InstallationMethod`.
- Package managers: `NPMPackageManager`, `CargoPackageManager`, `PipPackageManager`,
  `GolangPackageManager`, `GithubPackageManager`.
- Install path: `~/Library/Application Support/CodeEdit/Language Servers`.
- Installed packages are recorded in
  `SettingsData.LanguageServerSettings.installedLanguageServers` as
  `InstalledLanguageServer(packageName, isEnabled, version)`.
- Installation is executed in `PackageManagerInstallOperation` with progress and activity
  notifications.

**Integration gap:** no code found copies an installed server's binary path into
`developerSettings.lspBinaries` or reads `installedLanguageServers` inside `LSPService`. The
installer UI can install and list servers, but the running LSP service in this checkout does not
start them automatically. Marked VERIFIED by exhaustive symbol search; runtime confirmation was
not possible here.

## Shutdown

- Per workspace: `LSPService.closeWorkspace` calls `shutdown()` on each client.
- Per server: `stopServer` calls `shutdownAndExit()` and removes listeners.
- App quit: `AppDelegate.terminateLanguageServers()` waits up to 2 seconds for
  `stopAllServers()`, then `killAllServers()` sends `SIGKILL` to each pid, and always replies to
  the terminate request.
- `LSPService.stopAllServers()` uses a task group, removes all clients and cancels event tasks.
- `killAllServers()` calls `kill(server.pid, SIGKILL)`.

## End-to-end sequence

```mermaid
sequenceDiagram
    participant Doc as CodeFileDocument
    participant Svc as LSPService
    participant Srv as LanguageServer
    participant LC as InitializingServer (LanguageClient)
    participant P as LSP process
    participant Ed as TextView / LSPContentCoordinator
    participant STP as SemanticTokenHighlightProvider

    Doc->>Svc: didOpenNotification
    Svc->>Svc: findWorkspace(), getLanguage().lspLanguage
    alt client exists for (language, workspace)
        Svc->>Srv: reuse
    else no client
        Svc->>Srv: createServer(binary, workspacePath)
        Srv->>P: spawn via DataChannel.localProcessChannel
        Srv->>LC: InitializingServer(initializeParamsProvider)
        LC->>P: initialize
        P-->>LC: capabilities
        LC-->>Srv: ServerCapabilities
        Svc->>Svc: startListeningToEvents(key)
    end
    Svc->>Srv: openDocument(document)
    Srv->>LC: textDocument/didOpen
    LC->>P: JSON-RPC notification
    Srv->>Doc: setUp content coordinator + semantic provider
    Ed->>Srv: edits (250ms chunks) via documentChanged
    Srv->>LC: textDocument/didChange
    Srv->>STP: documentDidChange()
    STP->>Srv: semanticTokens/full or /delta
    Srv-->>STP: tokens
    STP-->>Ed: invalidated ranges
    Doc->>Svc: didCloseNotification on close
    Svc->>Srv: closeDocument(uri)
```
