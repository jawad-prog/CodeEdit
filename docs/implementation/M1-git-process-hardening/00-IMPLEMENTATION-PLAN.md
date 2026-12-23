# M1 Implementation Plan — Git Process Execution Hardening

## Objective

Remove shell interpretation from every in-scope Git execution path and replace it with
`Foundation.Process`, an explicit Git executable, argument arrays, explicit working directory,
separate stdout/stderr and real exit-status handling.

## Repository baseline

- Repository: `/home/jawad/Desktop/Projects/CodeEdit`
- Branch at start: `main`
- HEAD: `fa2aebd86373211c78626074b53ab75010767575`
- Working tree: clean except pre-existing untracked `docs/`
- Implementation branch: `m1-git-process-hardening`
- No commit, push, merge, rebase, reset or tag is permitted.

## Scope

In scope:
- `CodeEdit/Features/SourceControl/Client/GitClient*.swift`
- `CodeEdit/Features/SourceControl/Client/GitConfigClient.swift`
- Git-config consumers in `SourceControl` and `SourceControlSettings`
- `SourceControlManager` construction of `GitClient`
- Clone/checkout view models that construct `GitClient`
- Git executable availability check
- Git-related tests in `CodeEditTests`

Out of scope:
- LSP and language-server installation
- Terminal, tasks and SwiftTerm
- Source-control UI behavior beyond constructor changes
- Provider authentication and Keychain
- General `ShellClient` (still used by the installer and tests)

## Environment

- Current host: Linux, no Swift toolchain, no Xcode, no macOS SDK.
- Consequence: no compilation, no test execution, no runtime validation.
- Static validation only: source review, symbol search, argument audit.
- All build/test commands are documented as macOS-only in the report.

## Stages

1. Audit every Git call site.
2. Design the process runner and executable resolver.
3. Implement, then migrate every Git operation.
4. Add macOS-runnable regression tests; perform static checks here.
5. Second audit for shell fallbacks and unmigrated strings.
6. Write the implementation report.

## Deliverables

- `00-IMPLEMENTATION-PLAN.md` (this file)
- `01-GIT-CALLSITE-INVENTORY.md`
- `02-DESIGN-DECISIONS.md`
- `03-TEST-PLAN.md`
- `04-IMPLEMENTATION-REPORT.md`
