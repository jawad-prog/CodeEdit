# 03 — Git and Process Security

Status: source-validated. No command was executed with hostile input. Exploitability is
strongly suspected, not runtime-verified.

## Execution model

Every internal Git operation goes through:

```
GitClient.run(command)
  -> ShellClient.run("cd \"<workspace>\";git <command>")
  -> /bin/zsh -lic "<string>"
  -> git
```

Evidence:
- `CodeEdit/Features/SourceControl/Client/GitClient.swift` lines 57-82
  (`run`, `generateCommand`, `processCommonErrors`).
- `CodeEdit/Utils/ShellClient/Models/ShellClient.swift` lines 23-35
  (`generateProcessAndPipe`: arguments `["-lic", command]`, executable `/bin/zsh`).

There is no argument-array API and no direct `Process` invocation of `git` in the app.
`GitConfigClient.runConfigCommand` also builds a shell string
(`GitClient/GitConfigClient.swift` lines 31-41).

The shell is a **login, interactive** shell. It sources the user's zsh startup files, which may
define aliases/functions for `git`, alter `PATH`, print text, or run arbitrary user code. Output is
therefore not a clean Git protocol stream.

## Quoting helpers

`CodeEdit/Utils/Extensions/String/String+Escaped.swift`:

```swift
func escapedDirectory() -> String { "\"\(self.escapedQuotes())\"" }
func escapedQuotes() -> String { escape(replacing: #"""#) }
```

Only `"` is escaped, and the result is wrapped in double quotes. In zsh, inside double quotes,
`$`, backticks, `\` and `$(...)` are still interpreted. There is no single-quote helper.

## Command inventory

| Location | Command shape | Interpolated value | Source | Quoting | Risk |
|---|---|---|---|---|---|
| `GitClient.generateCommand` | `cd "<dir>";git <cmd>` | workspace path | user-chosen folder | double quotes only | command substitution in path |
| `GitConfigClient.runConfigCommand` | `cd "<dir>"; git config <key> <value>` | path, key, value | app/user | double quotes only | path/value expansion |
| `GitClient+Commit.commit` | `commit --message="<msg>"` | commit message, details | user | `"` replaced with `\"` | `$()`/backticks expand |
| `GitClient+Commit.add/reset` | `add '<path>' ...` | file paths | filesystem / repo | single quotes, no `'` escaping | quote breakout via `'` |
| `GitClient+Branches.deleteBranch` | `branch -d <name>` | branch name | repo/user | none | metacharacters |
| `GitClient+Branches.renameBranch` | `branch -m <old> <new>` | branch names | user | none | metacharacters |
| `GitClient+Branches.checkoutBranch` | `checkout [-b <new>] <target>` | branch names | repo/user | none | metacharacters |
| `GitClient+Branches.getCurrentBranch` | `for-each-ref ... refs/heads/<branch>` | current branch | repo | none | automatic code execution on refresh |
| `GitClient+Remote.addRemote` | `remote add <name> <location>` | name, URL | user | none | metacharacters |
| `GitClient+Remote.removeRemote` | `remote rm <name>` | remote name | repo/user | none | metacharacters |
| `GitClient+Pull.pullFromRemote` | `pull --rebase <remote> <branch>` | remote, branch | user/repo | none | metacharacters |
| `GitClient+Push.pushToRemote` | `push ... <remote> <branch>` | remote, branch | user/repo | none | metacharacters |
| `GitClient+Stash.stash` | `stash save --message="<msg>"` | stash message | user | double quotes only | expansion |
| `GitClient+Stash.apply/delete` | `stash apply stash@{<n>}` | integer index | app | none | low |
| `GitClient+CommitHistory.getCommitHistory` | `log ... "<branch>" -- "<file>"` | branch, file path | UI | double quotes only | expansion |
| `GitClient+Commit.getCommitChangedFiles` | `diff-tree ... <sha>` | commit SHA | git output | none | low (hex) |
| `GitClient+Clone.cloneRepository` | `clone <url> <path> --progress` | remote URL, local path | user | path double-quoted; URL raw | metacharacters |
| `PackageManagerProgressModel.executeInDirectory` | `cd "<dir>" && <args joined>` | install path, package args | registry | double quotes + raw join | registry-controlled |
| `NPMPackageManager.runNpmInstall` | `npm install <pkg>@<version> ...` | package name/version/extra packages | registry | none | registry-controlled |

`git` ref names cannot contain spaces, `~`, `^`, `:`, `?`, `*`, `[`, `\`, control characters, `..`,
`@{`, or end in `.lock`. They **can** contain `$`, `;`, `&`, `|`, `(`, `)`, backticks, quotes and
other shell metacharacters. File names can contain nearly anything except `/` and NUL, including
single quotes.

## Realistic scenarios

These are described, not executed.

### Scenario 1: commit message

User commits with the message:

```
$(touch /tmp/codeedit-canary)
```

The constructed command is:

```
cd "/path";git commit --message="$(touch /tmp/codeedit-canary)"
```

zsh performs command substitution before running Git. The canary file is created. The user typed
it, so this is primarily a footgun, but commit messages are commonly pasted from issue trackers,
changelogs or generated text.

### Scenario 2: branch name refresh (automatic)

A repository contains a branch named with shell syntax (for example a `$()` payload). When the
user checks it out, `getCurrentBranch()` interpolates the name unquoted into `for-each-ref`.
Merely refreshing source control can execute the payload. The attacker is the repository author,
and the user action is opening/checking out the repository.

### Scenario 3: file path

A repository contains a file named:

```
x'; touch /tmp/codeedit-canary; '
```

Staging it through the UI produces `git add 'x'; touch /tmp/codeedit-canary; ''`. The single quote
ends the quoted path and the rest runs. Opening a repository is enough to see the file; staging is
a user action.

### Scenario 4: remote name

`.git/config` can contain a remote named with shell metacharacters. The repository UI reads
remotes and offers operations using the name. Removing or pushing to that remote interpolates it
unquoted.

### Scenario 5: workspace path

A workspace folder named `$(...)` affects every Git command through `cd "<path>"`. This requires
the user to create or clone into such a path, but it is not exotic on shared or downloaded
directories.

### Scenario 6: registry metadata

The Mason registry is downloaded over HTTPS, its checksum file is saved but not verified, and
package names/versions plus source-build commands are joined into shell commands. A compromised
registry or MITM with a valid TLS path could turn installation into code execution.

## Process I/O, exit status, cancellation, environment

| Concern | Current behavior | Evidence |
|---|---|---|
| stdout | Merged with stderr into one `Pipe` | `ShellClient.generateProcessAndPipe` |
| stderr | Same pipe as stdout | same |
| exit status (sync) | Not checked; `run` reads to EOF and returns | `ShellClient.run` |
| exit status (async) | Checked only when the stream ends | `ShellClient.runAsync` |
| error detection | String matching (`fatal:`, `rejected`, `Switched to branch`) | `GitClient.processCommonErrors`, branch/commit code |
| cancellation | No `onTermination` to kill the child; sync read is not cancellation-aware | `ShellClient.run`, `runAsync` |
| timeout | None for Git operations | no timeout code |
| environment | Inherited from the login interactive shell | `/bin/zsh -lic` |
| working directory | Embedded in `cd` string, not `currentDirectoryURL` | `generateCommand` |

Consequences:
- A Git command can fail while the app treats its output as success, or vice versa.
- Long-running Git operations (clone, fetch, pull) cannot be cancelled cleanly from the app.
- Cancelling a package install task does not guarantee the child shell/package manager stops.
- zsh startup files can change which `git` runs.

## Recommended architecture (not implemented)

1. **Use `Process` directly with an argument array.**
   ```swift
   let process = Process()
   process.executableURL = gitURL       // resolved once, no shell
   process.arguments = ["commit", "-m", message]
   process.currentDirectoryURL = workspaceURL
   process.environment = controlledEnvironment
   ```
2. **Never build a shell string for internal Git.** If a shell is unavoidable, single-quote and
   escape embedded single quotes as `'\''`, and validate refs with `git check-ref-format`.
3. **Separate stdout and stderr**, read both concurrently, decode as UTF-8 with replacement, and
   decide success by `terminationStatus`.
4. **Support cancellation and timeout**: terminate the process, then escalate after a grace
   period.
5. **Control the environment**: fixed `PATH`, `HOME`, `LANG`, and disable interactive credential
   prompts (`GIT_TERMINAL_PROMPT=0`) or route them through an explicit credential UI.
6. **Keep the shell only where it is the product**: terminal sessions and user tasks.
7. **Registry**: verify the downloaded checksum, install with argument arrays, and treat registry
   metadata as untrusted input.

## Validation plan (macOS, disposable repository)

Do this only in `/tmp` on a test machine, never in this repository:

1. Create a disposable Git repository.
2. Create a branch whose name contains a benign canary payload that writes a file under `/tmp`.
3. Open the repository in a packaged CodeEdit build.
4. Check whether the canary file appears after source-control refresh.
5. Repeat for a file name with a single quote and for a commit message canary.
6. Delete the disposable repository and canary files.

Exact commands are in `10-MACOS-VALIDATION-RUNBOOK.md` section "Git injection canary".

## Assessment

| Property | Value |
|---|---|
| Severity | High |
| Confidence | Confirmed surface; exploitability strongly suspected |
| Security impact | Potential arbitrary command execution with user privileges |
| Correctness impact | Error handling is string-based; failures can be misreported |
| User impact | Opening or operating on a crafted repository can execute code |
| Required validation | macOS packaged app with a disposable repository |

No implementation was performed.
