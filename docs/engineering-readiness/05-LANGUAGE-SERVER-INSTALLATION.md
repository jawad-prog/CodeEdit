# 05 — Language Server Installation

Status: source-validated. The installation pipeline was not executed (macOS and network package managers required).

## End-to-end flow as intended

```mermaid
flowchart TD
    R1[RegistryManager.registryURL] --> R2[download registry.json.zip + checksums.txt]
    R2 --> R3[unzip into Application Support/CodeEdit/Language Servers]
    R3 --> R4[decode registry.json, filter category LSP]
    R4 --> R5[LanguageServersView list]
    R5 --> R6[RegistryItem.installMethod]
    R6 --> R7{package source}
    R7 -->|npm| N[NPM manager]
    R7 -->|cargo| C[Cargo manager]
    R7 -->|pypi| P[Pip manager]
    R7 -->|golang| G[Go manager]
    R7 -->|gem| GM[Gem: not implemented]
    R7 -->|github / binary| H[GitHub manager]
    N --> STEPS[PackageManagerInstallStep list]
    C --> STEPS
    P --> STEPS
    G --> STEPS
    H --> STEPS
    STEPS --> OP[PackageManagerInstallOperation]
    OP --> SHELL[PackageManagerProgressModel -> /bin/zsh -lic]
    SHELL --> INSTALLDIR[Language Servers/<package>]
    OP --> SETTINGS[installedLanguageServers packageName/version/isEnabled]
    SETTINGS --> LSPS[LSPService]
    LSPS --> BIN[LanguageServerBinary execPath]
    BIN --> PROC[language server process]
```

## End-to-end flow as implemented

The last two edges do not exist.

```
... -> installedLanguageServers[package] = InstalledLanguageServer(packageName, isEnabled, version)
     -> (no consumer)
LSPService -> languageConfigs <- developerSettings.lspBinaries only
```

Evidence:
- `Features/LSP/Registry/RegistryManager.swift`:
  - `installPath` = `Settings.baseURL/Language Servers` (line 18).
  - `installPackage` sets `installedLanguageServers[operation.package.name]`
    (lines 157-161).
- `Features/Settings/Pages/Extensions/Models/LanguageServerSettings.swift`:
  `InstalledLanguageServer` has only `packageName`, `isEnabled`, `version`.
- `Features/LSP/Service/LSPService.swift` lines 124-140: `languageConfigs` is built from
  `@AppSettings(\.developerSettings.lspBinaries)`.
- `PackageManagerProtocol.getBinaryPath(for:)` is implemented by the NPM, Cargo, Pip, Go and
  GitHub managers but is **never called** anywhere else in the app.
- `isEnabled` is used only in `LanguageServerRowView` for opacity/toggle and set by
  `RegistryManager.setPackageEnabled`. No process is started or stopped.

## Where the data flow breaks

**Break point:** after `RegistryManager.installPackage` records the installed package.

Reasons:
1. `InstalledLanguageServer` does not store an executable path.
2. `RegistryManager` does not expose a resolved binary for a package.
3. `LSPService` has no subscription to `installedLanguageServers`.
4. `LSPService.languageConfigs` is built once at init and never refreshed.
5. The enable toggle has no runtime effect.

## Does it affect every installation method?

Yes, for starting language servers. The break is after installation, in the settings-to-runtime
handoff, independent of how the bytes arrived (npm, cargo, pip, go, GitHub release, source build).
Every method records the same `InstalledLanguageServer` shape with no path.

Two secondary differences:
- `gem` (and some other package manager types) are not implemented at all
  (`InstallationMethod.packageManager(installPath:)` returns nil).
- Binary-download and source-build GitHub installs produce different directory layouts, and
  `getBinaryPath(for:)` differs per manager, so a future fix must resolve paths per manager.

## What works

- Registry download and listing.
- Install operation UI, progress, confirmation prompts, output log.
- Package manager command execution on a configured machine.
- Recording installed package name/version/enabled in global settings.
- Manual binary configuration through Developer Settings, if the server needs no custom args.

## What does not work

- Automatic use of the installed server.
- Enable/disable at runtime.
- Automatic restart or refresh after installation.
- Error surfacing if the server cannot start.
- Custom arguments and environment per server.

## Manual workaround

1. Install the server from Settings → Language Servers.
2. Find its executable under the install directory.
3. Open Developer Settings → LSP Binaries.
4. Add the language id (must match `LanguageIdentifier.rawValue`, e.g. `python`) and the absolute
   executable path.
5. Restart CodeEdit (the map is built at `LSPService.init`).
6. Open a file of that language inside a workspace.

Limitations: no args, no per-server env, and the registry enable toggle is irrelevant.

## Security notes in this flow

- The downloaded registry checksum file is written but **never verified**
  (`RegistryManager+HandleRegistryFile.swift` lines 16-48).
- Package names/versions and source-build commands are interpolated into shell commands
  (`PackageManagerProgressModel.executeInDirectory(in:_:)` line 58; `NPMPackageManager`
  lines 122-133).
- Cancelling an install cancels the Swift task but does not guarantee the child process is killed
  (`PackageManagerInstallOperation.cancel`; `ShellClient.runAsync` has no termination handler).
- Installation commands run in a login interactive shell.

## Acceptance criteria for a fix

- Installing a server makes it start for a matching document without a manual path entry.
- The resolved executable is stored or derivable per installed package and per manager layout.
- The enable toggle prevents/starts servers.
- Configuration changes take effect without a full app restart, or the UI explicitly restarts the service.
- Manual overrides take precedence over registry paths.
- Startup failures are visible to the user.
- Registry checksums are verified before use.
- Install commands use argument arrays rather than shell interpolation.

## Tests required

Unit:
- registry item → installation method → resolved binary path for each manager layout;
- settings round-trip includes the resolved path or package identity;
- enable/disable state transitions;
- manual override precedence.

Integration:
- install a fixture package (or mock package manager) and assert `LSPService` creates a client;
- restart/refresh behavior.

macOS-required:
- real npm/cargo/pip/go installs;
- real language server process startup;
- sandbox access to the install directory.

## Required validation environment

macOS 14+, Xcode, network, package managers installed, and a sandboxed signed build (to validate file access under the sandbox).
