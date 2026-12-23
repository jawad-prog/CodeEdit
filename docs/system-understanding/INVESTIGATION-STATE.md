# INVESTIGATION STATE

Last updated: 2026-12-22
Repository revision: `fa2aebd8` (`main`)
Phase: investigation and documentation only. No source, project or dependency changes.

## Completed stages

| Stage | Scope | Result |
|---|---|---|
| 1 | Establish repository state, branch, remotes, history, upstream comparison | Complete: fork equals upstream `main` at `fa2aebd8` |
| 2 | Map the full tracked tree and feature directories | Complete: 874 tracked files mapped |
| 3 | App lifecycle: entry point, delegate, document controller, open/quit paths | Complete: `03-application-lifecycle.md` |
| 4 | Workspace and document management | Complete: `07-workspace-and-document-management.md` |
| 5 | Editor engine: app integration and pinned package internals | Complete: `06-editor-engine.md` |
| 6 | LSP architecture, capabilities, registry | Complete: `08-language-server-protocol.md` |
| 7 | Terminal, tasks, Git, UI shell, settings, persistence, extensions, security, build, tests | Complete: numbered documents 05, 09-18 |
| 8 | Cross-module workflows and final synthesis | Complete: `19-cross-module-data-flow.md`, `00`, `ARCHITECTURE`, `MODULE-DEPENDENCIES`, `CRITICAL-WORKFLOWS` |

## Files inspected

- App source: the main entry points, document/workspace layer, editor models and views, LSP
  service/server/capabilities, registry, terminal/task pipeline, Git client and manager, settings
  core, extension host, notifications, search indexer, dependency injection, utilities, and
  representative UI views.
- Project files: `project.pbxproj` settings and targets, schemes, `Package.resolved`,
  `Info.plist`, entitlements, xcconfigs, test plan.
- CI: all workflow files and release/test scripts.
- Tests: every test class and test function name, plus helper files.
- External packages at pinned revisions: CodeEditSourceEditor (`ee0c00a`), CodeEditTextView
  (`d7ac3f1`), CodeEditKit (`ad28213`), CodeEditLanguages (`331d5db`). Inspected file trees and
  key architecture files; not every source file.

## Systems understood

- Native macOS document model and window shell.
- Workspace file tree, FSEvents, and file operations.
- Editor/ tab/ split layout and restoration.
- Text editing stack and highlighting pipeline.
- LSP process lifecycle, document sync and semantic tokens.
- Terminal, shell integration and task execution.
- Git via shell, status parsing and source-control UI state.
- Settings and persistence across five storage mechanisms.
- Finder Sync and ExtensionKit extension models.
- Sandbox/entitlements and release pipeline.

## Outstanding questions

1. Does the LaunchServices election-database write succeed under the App Sandbox at runtime?
2. Are the `@Environment(\.openWindow)` uses in `AppDelegate` and `CodeEditDocumentController` functional outside a SwiftUI view?
3. Do multiple `SoftwareUpdater` instances conflict at runtime?
4. How much memory/process lifetime is retained by `TerminalCache` after a workspace closes?
5. Is `$(TeamIdentifierPrefix)` accepted as an app-group identifier?
6. Which package pulls in `FSEventsWrapper`, `swift-glob`, `AnyCodable` and `swift-syntax`?
7. Does any external component read `recover.workspaces`?
8. How does the registry installation UX expect users to connect an installed binary to `LSPService`?
9. What is the measured performance on multi-megabyte files?
10. Are extension entitlements (`.workspace`, `.currentfile`) enforced anywhere outside `CodeEditKit`'s type definitions?

## Unverified assumptions

- AppKit launch ordering and scene restoration order.
- Terminal view deallocation determining shell lifetime.
- Workspace replace eventually updating open documents through `NSFilePresenter`.
- Extension process sandbox inheriting the host app's sandbox.
- Sparkle updater singleton expectation.
- Shell-string injection exploitability (surface verified, exploit not tested).

## Known limitations

- No macOS/Xcode host: nothing was built, run, profiled or tested.
- No dynamic analysis.
- External packages described only from the pinned source where inspected.
- File counts differ from the task brief's estimate; the checkout was treated as authoritative.

## Next investigation step (if work resumes)

Priority order for a follow-up phase:
1. Reproduce the LSP registry → `LSPService` binary wiring gap and the `openWindow` environment issues on a macOS host.
2. Audit shell interpolation for Git with crafted branch/remote/path values.
3. Add lifecycle and persistence tests around workspace open/close/quit.
4. Measure large-file editing performance and workspace-close process cleanup.
5. Decide whether `completionDelegate`/`jumpToDefinitionDelegate` should be wired into `SourceEditor`.

No implementation should begin until the handover is reviewed and explicit authorization is given.
