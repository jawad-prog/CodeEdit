# MASTER INDEX

Documentation for understanding the CodeEdit codebase at
`fa2aebd8` (`main`, v0.3.6 build 47).

Read in this order for a first pass:

1. `00-executive-overview.md`
2. `01-repository-and-fork-analysis.md`
3. `ARCHITECTURE.md`
4. `MODULE-DEPENDENCIES.md`
5. `CRITICAL-WORKFLOWS.md`
6. The numbered document for the subsystem you need.

## Numbered documents

| File | Contents |
|---|---|
| `00-executive-overview.md` | What CodeEdit is, technologies, one-page architecture, highest-value findings |
| `01-repository-and-fork-analysis.md` | Git state, fork vs upstream, history, release metadata |
| `02-project-structure.md` | Top-level and feature directory map with responsibilities |
| `03-application-lifecycle.md` | Launch, open routes, restoration, termination, sequence diagrams |
| `04-architecture-and-module-boundaries.md` | Targets, layering, ownership matrix, dependency rules |
| `05-ui-and-navigation.md` | Window composition, navigator/inspector/utility, AppKit-SwiftUI interop |
| `06-editor-engine.md` | Editor packages, text view internals, highlighting, LSP sync, undo, performance |
| `07-workspace-and-document-management.md` | NSDocument model, file tree, FSEvents, tabs, restoration, lifecycle |
| `08-language-server-protocol.md` | LSPService, LanguageServer, transport, init params, capabilities, registry, gaps |
| `09-terminal-and-task-execution.md` | SwiftTerm terminal, shell integration, terminal cache, task execution and signals |
| `10-git-and-source-control.md` | Shell-backed Git client, status parser, manager, UI, accounts |
| `11-settings-and-configuration.md` | Global settings, `@AppSettings`, injection, workspace settings, precedence |
| `12-data-and-persistence.md` | Every persistent store and its schema |
| `13-macos-system-integration.md` | NSDocument, windows, menus, URL scheme, Finder, FSEvents, sandbox |
| `14-extensions-and-finder-integration.md` | Finder Sync handoff, ExtensionKit discovery, XPC, CodeEditKit scenes |
| `15-dependencies-and-external-projects.md` | All 34 resolved packages, direct/transitive, criticality |
| `16-security-and-entitlements.md` | Sandbox, entitlements, runtime exceptions, shell risks, credentials |
| `17-build-and-distribution.md` | Targets, configurations, schemes, CI, signing, notarization, Sparkle |
| `18-testing-and-quality.md` | Test targets, coverage map, skipped tests, gaps |
| `19-cross-module-data-flow.md` | Ten end-to-end workflows with sequence diagrams |
| `20-known-issues-and-technical-debt.md` | Prioritized technical debt with evidence |
| `21-glossary-and-domain-model.md` | Terms and domain class diagram |
| `22-investigation-coverage.md` | What was verified, inferred, unknown or not implemented |

## Cross-cutting documents

| File | Contents |
|---|---|
| `ARCHITECTURE.md` | Condensed system architecture and design decisions |
| `MODULE-DEPENDENCIES.md` | Internal subsystem and external package dependency graph |
| `CRITICAL-WORKFLOWS.md` | The workflows a new owner must know |
| `INVESTIGATION-STATE.md` | Investigation log, open questions and resume instructions |

## Evidence convention

- **VERIFIED**: read directly in the checked-out source.
- **INFERRED**: strongly supported, but not confirmed at runtime.
- **UNKNOWN**: not enough evidence.
- **NOT IMPLEMENTED**: no implementation in the investigated scope.

Every claim of consequence names a file and usually a type or function. External package behavior
is marked as such. No source file was modified to produce this documentation.
