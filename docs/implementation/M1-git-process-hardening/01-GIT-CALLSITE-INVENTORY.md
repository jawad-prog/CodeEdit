# 01 — Git Call-Site Inventory

Every Git execution path found in the repository before migration.
Legend: **UC** = user-controlled, **RC** = repository-controlled, **AC** = app-controlled.

## Execution primitives

| ID | Location | Existing implementation | Arguments | Inputs | Expected stdout | Expected stderr | Exit behavior | New implementation | Tests |
|---|---|---|---|---|---|---|---|---|---|
| EX-1 | `GitClient.run(_ command: String)` | `ShellClient.run` → `/bin/zsh -lic` | arbitrary command string | UC/RC/AC | merged output | merged into stdout | ignored | `GitProcessRunner.run([String])` | argument/exit tests |
| EX-2 | `GitClient.runLive(customCommand:)` | `ShellClient.runAsync` → `/bin/zsh -lic` | arbitrary command string | UC/RC/AC | streamed merged lines | merged | checked only at end | `GitProcessRunner.stream([String])` | clone test |
| EX-3 | `GitConfigClient.runConfigCommand` | `ShellClient.run` → `/bin/zsh -lic` | `git config ...` | UC/AC | value | error text | ignored | `GitProcessRunner.run` | config tests |
| EX-4 | `GitCloneViewModel.isGitInstalled` | `Process` running `/usr/bin/which git` | `git` | AC | path | none | status checked | `GitClient.isGitAvailable` | resolver test |

## Repository and status

| ID | Operation | Location | Existing command | Inputs | Expected output | New arguments | Tests |
|---|---|---|---|---|---|---|---|
| G-01 | Repository discovery | `GitClient+Validate.validate` | `rev-parse --is-inside-work-tree` | cwd | `true`/`false` | `["rev-parse", "--is-inside-work-tree"]` | existing behavior |
| G-02 | Repository init | `GitClient+Initiate.initiate` | `init` | cwd | init text | `["init"]` | integration |
| G-03 | Status | `GitClient+Status.getStatus` | `status -z --porcelain=2 -u` | cwd | NUL-separated records | `["status","-z","--porcelain=2","-u"]` | existing parser test |
| G-04 | Discard file changes | `GitClient+Status.discardChanges` | `restore '<path>'` | file path (UC/RC) | none | `["restore","--",path]` | canary/path test |
| G-05 | Discard all changes | `GitClient+Status.discardAllChanges` | `restore .` | cwd | none | `["restore","--","."]` | integration |
| G-06 | Short status + ahead/behind | `GitClient+Commit.numberOfUnsyncedCommits` | `status -sb --porcelain=v2` | cwd | branch line | `["status","-sb","--porcelain=v2"]` | parser test |
| G-07 | Changed files for commit | `GitClient+Commit.getCommitChangedFiles` | `diff-tree ... <sha>` | commit SHA (RC) | tab-separated lines | `["diff-tree","--no-commit-id","--name-status","-r",sha]` | integration |

## Commit, staging and history

| ID | Operation | Location | Existing command | Inputs | Expected output | New arguments | Tests |
|---|---|---|---|---|---|---|---|
| G-08 | Commit | `GitClient+Commit.commit` | `commit --message="<msg>"` | message/details (UC) | commit summary | `["commit","--message",combined]` | message metacharacter tests |
| G-09 | Stage files | `GitClient+Commit.add` | `add '<path>' ...` | paths (UC/RC) | none | `["add","--"] + paths` | hyphen/space/unicode/quote tests |
| G-10 | Unstage files | `GitClient+Commit.reset` | `reset '<path>' ...` | paths (UC/RC) | none | `["reset","--"] + paths` | integration |
| G-11 | Commit history | `GitClient+CommitHistory.getCommitHistory` | `log ... "<branch>" -- "<file>"` | branch/file (UC/RC) | NUL records | `["log", ..., branch?, "--", file?]` | parser/integration |

## Branches

| ID | Operation | Location | Existing command | Inputs | Expected output | New arguments | Tests |
|---|---|---|---|---|---|---|---|
| G-12 | List branches | `GitClient+Branches.getBranches` | `branch --format "..." -a|-r` | remote filter | branch lines | `["branch","--format",format,"-a"/"-r"]` | integration |
| G-13 | Current branch | `GitClient+Branches.getCurrentBranch` | `branch --show-current`; `for-each-ref ... refs/heads/<name>` | branch (RC) | ref + tracking | `["branch","--show-current"]`; `["for-each-ref","--format",..., "refs/heads/"+name]` | branch canary |
| G-14 | Delete branch | `GitClient+Branches.deleteBranch` | `branch -d <name>` | branch (RC/UC) | deletion text | `["branch","-d",name]` | integration |
| G-15 | Rename branch | `GitClient+Branches.renameBranch` | `branch -m <old> <new>` | names (UC) | none | `["branch","-m",old,new]` | integration |
| G-16 | Checkout branch | `GitClient+Branches.checkoutBranch` | `checkout [-b <new>] <target>` | branch (RC/UC) | switch text (stderr) | `["checkout", "-b", new, src]` or `["checkout", target]` | branch canary |

## Remotes

| ID | Operation | Location | Existing command | Inputs | Expected output | New arguments | Tests |
|---|---|---|---|---|---|---|---|
| G-17 | List remotes | `GitClient+Remote.getRemotes` | `remote -v` | cwd | name/url lines | `["remote","-v"]` | parser test |
| G-18 | Add remote | `GitClient+Remote.addRemote` | `remote add <name> <location>` | name/URL (UC) | none | `["remote","add",name,location]` | URL metacharacter test |
| G-19 | Remove remote | `GitClient+Remote.removeRemote` | `remote rm <name>` | name (RC/UC) | none | `["remote","rm",name]` | integration |
| G-20 | Remote URL | `GitClient+Remote.getRemoteURL` | `ls-remote --get-url` | cwd | URL or fatal | `["ls-remote","--get-url"]` | no-remote mapping |

## Fetch, pull, push

| ID | Operation | Location | Existing command | Inputs | Expected output | New arguments | Tests |
|---|---|---|---|---|---|---|---|
| G-21 | Fetch | `GitClient+Fetch.fetchFromRemote` | `fetch` | cwd | fetch text | `["fetch"]` | integration |
| G-22 | Pull | `GitClient+Pull.pullFromRemote` | `pull --rebase/--no-rebase [remote branch]` | remote/branch (UC/RC) | pull text | `["pull", flag, remote?, branch?]` | integration |
| G-23 | Push | `GitClient+Push.pushToRemote` | `push [flags] [remote branch]` | remote/branch (UC/RC) | push text | `["push", flags..., remote?, branch?]` | integration |

## Stash

| ID | Operation | Location | Existing command | Inputs | Expected output | New arguments | Tests |
|---|---|---|---|---|---|---|---|
| G-24 | Stash save | `GitClient+Stash.stash` | `stash save --message="<msg>"` | message (UC) | stash text | `["stash","save","--message",msg]` or `["stash"]` | message test |
| G-25 | Stash pop | `GitClient+Stash.stashPop` | `stash pop` | cwd | stash text | `["stash","pop"]` | integration |
| G-26 | Stash list | `GitClient+Stash.stashList` | `stash list --date=local` | cwd | entries | `["stash","list","--date=local"]` | parser test |
| G-27 | Stash apply | `GitClient+Stash.applyStashEntry` | `stash apply stash@{n}` | index (AC) | stash text | `["stash","apply","stash@{n}"]` | integration |
| G-28 | Stash drop | `GitClient+Stash.deleteStashEntry` | `stash drop stash@{n}` | index (AC) | stash text | `["stash","drop","stash@{n}"]` | integration |

## Clone

| ID | Operation | Location | Existing command | Inputs | Expected output | New arguments | Tests |
|---|---|---|---|---|---|---|---|
| G-29 | Clone | `GitClient+Clone.cloneRepository` | `clone <url> <path> --progress` (streamed) | URL/path (UC) | progress lines on stdout/stderr | `["clone",url,path,"--progress"]` streamed | clone integration |

## Config

| ID | Operation | Location | Existing command | Inputs | Expected output | New arguments | Tests |
|---|---|---|---|---|---|---|---|
| G-30 | Config get | `GitConfigClient.get` | `git config [--global] <key>` | key (AC/UC) | value or empty | `["config",("--global")?, key]` | missing key returns nil |
| G-31 | Config set | `GitConfigClient.set` | `git config [--global] <key> <value>` | key/value (UC) | none | `["config",("--global")?, key, value]` | value metacharacter test |
| G-32 | Config unset | `GitConfigClient.set` (empty value) | `git config [--global] --unset <key>` | key | none | `["config",("--global")?, "--unset", key]` | missing key no-op |

## Call sites that construct Git clients

| Location | Change |
|---|---|
| `SourceControl/SourceControlManager.swift` | `GitClient(directoryURL:)` |
| `SourceControl/Clone/ViewModels/GitCloneViewModel.swift` | `GitClient(directoryURL:)`; availability via `GitClient.isGitAvailable` |
| `SourceControl/Clone/ViewModels/GitCheckoutBranchViewModel.swift` | `GitClient(directoryURL:)` |
| `SourceControl/Views/SourceControlPullView.swift` | `GitConfigClient()` |
| `Settings/Pages/SourceControlSettings/SourceControlGitView.swift` | `GitConfigClient()` |
| `Settings/Pages/SourceControlSettings/SourceControlGeneralView.swift` | remove unused client |
| `Settings/Pages/SourceControlSettings/Models/IgnorePatternModel.swift` | `GitConfigClient()` |
| `CodeEditTests/Features/SourceControl/GitClientTests.swift` | `GitClient(directoryURL:)` |

## Deliberately excluded shell/process paths

| Location | Why excluded |
|---|---|
| `Utils/ShellClient/Models/ShellClient.swift` | General process infrastructure; still used by language-server installers |
| `LSP/Registry/PackageManagers/Install/PackageManagerProgressModel.swift` | Language-server installation (M2 candidate) |
| `TerminalEmulator/*` | Terminal execution |
| `Tasks/*` | Task execution |
| `Settings/Pages/GeneralSettings/GeneralSettingsView.swift` (`fallbackShellInstallation`) | CLI installation via `osascript`, not Git |
| `NavigatorArea/ProjectNavigator/OutlineView/ProjectNavigatorMenuActions.swift` (`openWithExternalEditor`) | `/usr/bin/open`, not Git |
