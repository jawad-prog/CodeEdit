# 01 — Repository and Fork Analysis

Status: VERIFIED at investigation time (2026-12-22).

## Checked-out state

| Property | Value | Evidence |
|---|---|---|
| Path | `/home/jawad/Desktop/Projects/CodeEdit` | session environment |
| Branch | `main` | `git status --branch` |
| Upstream tracking | `origin/main` | `git status --branch` |
| HEAD | `fa2aebd86373211c78626074b53ab75010767575` | `git rev-parse HEAD` |
| HEAD subject | `macOS Tahoe Navigator, Inspector, and Utility Area (#2126)` | `git log` |
| Working tree | clean | `git status --short` |
| Remotes | `origin https://github.com/jawad-prog/CodeEdit.git` | `git remote -v` |
| Other remotes | none | `git remote -v` |
| Local branches | `main` only | `git branch -a` |
| Tags | none in this clone | `git tag` |
| Commits reachable | 2,186 | `git rev-list --count HEAD` |
| Tracked files | 874 | `git ls-files | wc -l` |

The task brief estimated "1,182+ repository tree entries". The actual tracked-file count is 874.
The difference is likely tree entries versus files, or a different revision. No 1,182-entry
state exists in this checkout.

## Fork versus upstream

`git ls-remote https://github.com/CodeEditApp/CodeEdit HEAD refs/heads/main` returned:

```
fa2aebd86373211c78626074b53ab75010767575  HEAD
fa2aebd86373211c78626074b53ab75010767575  refs/heads/main
```

This is the same commit as local HEAD. Conclusions:

1. The fork contains **no fork-specific commits** at this revision.
2. It contains **no added or removed files** relative to upstream `main`.
3. It contains **no modified application behavior, dependencies or architecture** relative to
   upstream `main`.
4. There are no divergent architectural decisions to reconcile.
5. The fork is simply a clone of upstream at the current `main` tip.

Caveat: upstream `main` moves. This comparison is a point-in-time fact, not a permanent one.
No upstream remote is configured locally, so future comparison requires `git fetch` from the
upstream URL (not performed, because this phase is read-only).

## History and release state

Recent history (newest first):

```
fa2aebd8 macOS Tahoe Navigator, Inspector, and Utility Area (#2126)
cec6287a Fix: Prevent git popup when Source Control is disabled (#2138) (#2148)
78c3be9c Fix/deprecations memory leak entitlements (#2147)
d0adbb2f macOS Tahoe Tab Bar (#2130)
e2987763 macOS Tahoe Toolbar (#2122)
5c2d8ec4 Adjust Git Status Parsing to Better Handle Null Chars (#2132)
0abc12f2 Fix Alignment In Git Clone Panel (#2131)
5f48f0ae Added closing tabs with middle click (#2127)
82d39ccc Improve LSP Install UX (#2101)
bdf21ac0 fix(quickopen): prevent crash by providing UndoManagerRegistration (#2124)
05704cb7 Correctly Set Up EditorManager on New Workspaces (#2114)
7e51213b [chore] Update CodeEditSourceEditor to `v0.15.1` (#2113)
9e4ef8e9 Bump Build Number to 47 (#2112)
3b244312 Bump Version to `0.3.6` (#2111)
86a08eb9 Correctly Handle Language Server Timeout When Quitting (#2110)
```

Version metadata:
- `CFBundleShortVersionString` = `0.3.6` (`CodeEdit/Info.plist`).
- `CFBundleVersion` = `47` (`CodeEdit/Info.plist`, `CURRENT_PROJECT_VERSION`).
- Build configurations are `Alpha`, `Beta`, `Debug`, `Pre`, `Release`
  (`CodeEdit.xcodeproj/project.pbxproj`; `Configs/*.xcconfig`).

## Potentially outdated upstream components

These are observations, not verified upstream defects:

- `Documentation.docc` references types and views that no longer exist or were renamed, such as
  `FolderMonitor`, `CommandPaletteView`, `JumpBarView`, `TabBarView`
  (`Documentation.docc/Documentation.md`, `Documentation.docc/App Window/App Window.md`).
- The LSP capability layer is ahead of the UI wiring: many request methods exist but are unused
  outside their own files. See `08-language-server-protocol.md`.
- The registry installs language servers, but `LSPService` reads binaries only from developer
  settings. See `08-language-server-protocol.md`.

No synchronization, reset or merge was performed. Nothing in the repository was modified.
