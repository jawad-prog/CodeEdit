# 00 — Executive Assessment

Milestone: runtime validation and engineering readiness
Repository: `/home/jawad/Desktop/Projects/CodeEdit`
Branch: `main`
HEAD: `fa2aebd86373211c78626074b53ab75010767575`
Date: 2026-12-22
Environment: Linux (`x86_64`), no Swift toolchain, no Xcode, no macOS SDK.

## Verdict

CodeEdit is a substantial, working-shaped macOS application, but it is **not ready for broad feature work or a release hardening claim** without fixing a small number of high-impact defects first.

The highest-risk areas are:

1. **Shell command construction for Git.** Git commands are assembled as strings and executed through `/bin/zsh -lic`. User- and repository-controlled values (commit messages, branch names, remote names, file paths, workspace paths) reach those strings with insufficient escaping.
2. **Document close/save lifecycle.** `NSDocument.canClose` is asynchronous, but the app reads its result synchronously through an `UnsafeMutablePointer`. Cancelling a quit may also leave the application waiting for a terminate reply.
3. **LSP product wiring.** Document sync and semantic highlighting are integrated and tested. Almost every other LSP capability is a protocol wrapper with no UI. Installed language servers from the registry are not connected to the running service.
4. **Registry install integrity.** The registry zip is unzipped without verifying the downloaded checksums, and package metadata is interpolated into shell commands.
5. **Workspace replace versus unsaved editor buffers.** Workspace find-and-replace writes files directly and can overwrite unsaved editor content.

## Readiness by dimension

| Dimension | Assessment | Basis |
|---|---|---|
| Architecture | Coherent, documented, but hub-and-spoke coupling around `WorkspaceDocument` | Source inspection |
| Build reproducibility | Not verified in this environment; macOS/Xcode required | No toolchain |
| Test protection | Meaningful for indexing, file manager, LSP sync, tasks; weak for lifecycle, Git, settings, extensions | Test source inspection |
| Security | Needs work before claiming hardened developer-tool security | Static inspection |
| LSP correctness | Document sync solid; lifecycle and concurrency gaps; UI largely absent | Source and existing tests |
| Document integrity | Several plausible data-loss and race paths | Source inspection; runtime unverified |
| macOS integration | Structurally sound; several runtime questions unresolved | Source inspection |
| Maintainability | Good internal docs; stale DocC; global singletons; large hub objects | Source inspection |
| Performance | Design is performance-aware; no measurements available | Source inspection only |

## What was actually validated

- Git state and fork/upstream equality: **verified through Git commands**.
- Source claims in all 28 system-understanding documents: **re-checked against HEAD source**, no source change since documentation.
- Existing test inventory: **verified by reading test files**.
- Runtime behavior: **not verified**. Nothing was built, signed, launched, or tested.

## What cannot be established here

- Whether LaunchServices election-database writes succeed under the sandbox.
- Whether `@Environment(\.openWindow)` works in the two non-view call sites.
- Whether multiple Sparkle updater instances conflict at runtime.
- Whether terminal shells outlive workspace closure.
- Whether app-group entitlements are valid under a real signing identity.
- Whether the asynchronous `canClose` pointer usage actually produces a use-after-free or wrong close decision in practice.
- Large-file latency and memory behavior.

These are listed with exact validation procedures in `06-MACOS-RUNTIME-VALIDATION.md` and
`10-MACOS-VALIDATION-RUNBOOK.md`.

## Recommended first work

Do the security and data-integrity fixes before LSP feature work:

1. Replace shell-string Git execution with `Process` and argument arrays.
2. Verify registry checksums and avoid shell interpolation in installers.
3. Repair document close/quit lifecycle.
4. Connect installed language servers to `LSPService`.
5. Then add LSP UI capabilities on top of a correct lifecycle.

The roadmap in `09-IMPLEMENTATION-ROADMAP.md` keeps these as separate, targeted milestones.

## Explicit statement

No implementation was started. No Swift source, Xcode project, dependency, build setting or test
file was modified. Only files under `docs/engineering-readiness/` were created.
