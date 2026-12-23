# 22 — Investigation Coverage

Status: self-assessment. Files inspected is not the same as systems understood.

## Scope map

| Area | Coverage | Evidence gathered |
|---|---|---|
| Repository state and fork comparison | COMPLETE | Git state, upstream `ls-remote`, history, file count |
| Top-level and feature structure | COMPLETE | Full tracked-file tree mapped by directory |
| App entry, delegate, document controller | COMPLETE | Read in full |
| Workspace document and file manager | COMPLETE | Read core files; inspected event/operation extensions |
| Editor layout, tabs, instances, restoration | COMPLETE | Read core files and state restoration |
| Editor engine (app side) | COMPLETE | `CodeFileView`, `CodeFileDocument`, `EditorInstance`, LSP coordinators |
| Editor engine (package side) | PARTIAL | Pinned CodeEditSourceEditor/TextView checkouts; read key architecture files, not every file |
| Syntax highlighting | COMPLETE (architecture) | Tree-sitter thresholds, highlighter pipeline, semantic tokens |
| LSP service/client/capabilities | COMPLETE | Service, server, events, document sync, semantic tokens, all capability filenames |
| LSP registry | COMPLETE (app side) | Registry manager, item model, install methods, settings; package-manager internals only skimmed |
| Terminal | COMPLETE (app side) | Terminal view, shell view, cache, shell integration, settings |
| SwiftTerm internals | NOT INVESTIGATED | External dependency; app-side usage only |
| Tasks | COMPLETE | Task model, active task, manager, terminal view, notifications |
| Git client and manager | COMPLETE | Core client, status parser, all operation extension names, manager wrapper |
| Git provider accounts | PARTIAL | Models, sign-in view, keychain boundary; not every router/model read |
| UI shell and navigation | COMPLETE (structure) | Split controller, workspace view, navigator, inspector, utility, toolbar, commands |
| Individual UI screens | PARTIAL | Representative views read; not every settings/detail view |
| Settings model and persistence | COMPLETE | Singleton, schema root, injection, workspace settings, themes |
| Persistence inventory | COMPLETE | All stores and GRDB schemas |
| macOS integration | COMPLETE | Info.plist, entitlements, document types, URL scheme, app groups |
| Extensions/Finder | COMPLETE | FinderSync, discovery, XPC host, CodeEditKit model |
| Dependencies | COMPLETE (inventory) | All 34 pins, direct/transitive classification, import map |
| Security/entitlements | COMPLETE (static) | Entitlements, runtime exceptions, shell surfaces, credentials |
| Build/distribution | COMPLETE | Targets, configurations, schemes, CI workflows, signing, appcast |
| Tests | COMPLETE (mapping) | Test plan, all test class and function names |
| Runtime behavior | NOT TESTED | No macOS host; nothing was built or executed |

## Quantitative summary

From the checkout:
- 874 tracked files.
- 663 files under `CodeEdit/`.
- 47 files under `CodeEditTests/`, 11 under `CodeEditUITests/`.
- 14 files under `OpenWithCodeEdit/`.
- 34 resolved SwiftPM packages.
- 4 native targets.
- 5 build configurations.
- 2 shared schemes.

Documents produced: 23 numbered documents (00-22) plus this coverage report, and 4
cross-cutting documents (`MASTER-INDEX`, `ARCHITECTURE`, `MODULE-DEPENDENCIES`,
`CRITICAL-WORKFLOWS`) plus `INVESTIGATION-STATE`.

External package checkouts inspected at pinned revisions:
- CodeEditSourceEditor `ee0c00a` (v0.15.1)
- CodeEditTextView `d7ac3f1` (v0.12.1)
- CodeEditKit `ad28213` (v0.1.2)
- CodeEditLanguages `331d5db` (v0.1.20)

## Confidence classification

### VERIFIED
- Fork equals upstream at HEAD.
- NSDocument-based workspace/file architecture.
- Editor engine ownership by CodeEditSourceEditor/TextView.
- LSP document sync and semantic-token pipeline.
- LSP UI gap for non-semantic features.
- Registry/LSPService binary disconnect.
- Git via shell `git`, not a library.
- Terminal/task execution via SwiftTerm PTY.
- Settings JSON, workspace JSON, UserDefaults, SQLite, Keychain persistence.
- Sandbox and entitlements.
- Build/test/release workflow structure.
- Test coverage map.

### INFERRED
- Exact AppKit launch ordering.
- Terminal cache leak on workspace close.
- `openWindow` environment reliability outside views.
- Multiple Sparkle updaters causing problems.
- Workspace replace not refreshing open documents.
- Extension entitlement enforcement.
- App-group validity of `$(TeamIdentifierPrefix)`.
- Runtime impact of hardened-runtime exceptions.

### UNKNOWN
- Behavior of `WelcomeWindow`, `AboutWindow` and `SwiftTerm` internals beyond their app-facing APIs.
- Origin of transitive packages `FSEventsEventsWrapper`, `swift-glob`, `AnyCodable`, `swift-syntax`.
- Whether an external component reads `recover.workspaces`.
- Actual performance on very large files.
- Runtime behavior of FSEvents/Git refresh under load.
- Whether LaunchServices DB writes succeed under the sandbox at runtime.

### NOT IMPLEMENTED (in investigated scope)
- App-level LSP completion, hover, definition, references, rename, formatting UI.
- LSP server-request handling and most server notifications.
- Push-diagnostic display.
- App-level snippet integration.
- CodeEditCLI.
- iCloud/CloudKit sync.
- Security-scoped bookmark persistence.

## Limitations

- This host is Linux. The project requires macOS and Xcode. No build, test, or UI run was possible.
- No dynamic analysis, instrumentation, or profiling was performed.
- External package behavior is described from the pinned source where inspected and from the app's usage otherwise.
- The task brief's "1,182+ tree entries" does not match the 874 tracked files; the actual checkout was treated as authoritative.
