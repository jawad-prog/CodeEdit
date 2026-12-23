# 09 — Terminal and Task Execution

Status: VERIFIED from app source. PTY internals belong to SwiftTerm and are not reimplemented here.

## Two different execution paths

They share SwiftTerm's PTY machinery, but they are separate features:

| Aspect | Terminal | Task |
|---|---|---|
| Entry | `UtilityAreaTerminalView` → `TerminalEmulatorView` | Task toolbar → `TaskManager` → `CEActiveTask` |
| Process owner | `CELocalShellTerminalView.process` (`SwiftTerm.LocalProcess`) | `CEActiveTaskTerminalView.process`, same base class |
| Command | Interactive shell session | One shell command passed as `-lic "<command>"` |
| Lifetime | Persisted in `TerminalCache` until tab removed | Tracked in `TaskManager.activeTasks` |
| Output | User terminal | Task output view / activity notifications |
| Control | User types into shell | suspend/resume/terminate/interrupt through signals |
| Environment | Shell integration + inherited env | Inherited env + task env vars + `CE_DISABLE_HISTORY=1` |

## Terminal architecture

```mermaid
flowchart TD
    UIV[UtilityAreaTerminalView]
    UIVM[UtilityAreaViewModel]
    TEV[TerminalEmulatorView NSViewRepresentable]
    CACHE[TerminalCache singleton UUID -> CELocalShellTerminalView]
    CLS[CELocalShellTerminalView]
    CTV[CETerminalView SwiftTerm TerminalView subclass]
    LP[SwiftTerm LocalProcess PTY]
    SH[Shell bash/zsh]
    SI[ShellIntegration scripts in app bundle]
    COORD[TerminalEmulatorView.Coordinator]

    UIVM --> UIV
    UIV --> TEV
    TEV --> CACHE
    TEV --> CLS
    CLS --> CTV
    CLS --> LP
    LP --> SH
    CLS --> SI
    TEV --> COORD
    COORD --> CLS
```

Key files:
- `Features/TerminalEmulator/Views/TerminalEmulatorView.swift`
- `Views/CELocalShellTerminalView.swift`
- `Views/CETerminalView.swift`
- `Views/TerminalEmulatorView+Coordinator.swift`
- `Model/TerminalCache.swift`
- `Model/Shell.swift`
- `Model/ShellIntegration.swift`
- `Model/CurrentUser.swift`
- `Features/UtilityArea/TerminalUtility/*`

### SwiftTerm integration

`CELocalShellTerminalView` is documented as a near-1:1 copy of SwiftTerm's
`LocalProcessTerminalView`, changed to use CodeEdit's `CETerminalView` so a zero-sized frame does
not clear the terminal. That change lets terminals keep running while removed from the view
hierarchy.

- `Terminal(delegate:options: scrollback: 2000)` and `LocalProcess(delegate:)` are created in
  `setup()`.
- `startProcess` builds the environment from `Terminal.getEnvironmentVariables()`, adds
  `TERM_PROGRAM=CodeEditApp_Terminal`, chooses the shell, optionally configures shell
  integration, and calls `process.startProcess(executable:args:environment:execName:currentDirectory:)`.
- Input goes from the terminal to the process in `send(source:data:)`; output goes from
  `dataReceived(slice:)` into `feed(byteArray:)`.
- Resize uses `PseudoTerminalHelpers.setWinSize(masterPtyDescriptor:windowSize:)`.
- Clipboard copy writes to `NSPasteboard.general`.
- `processTerminated` is forwarded to the coordinator.

### Shell selection and integration

`Shell` supports `bash` and `zsh`. Selection:
1. Explicit shell from UI, if given.
2. User setting `.system` → `Shell.autoDetectDefaultShell()` from the current user's shell.
3. `.bash` or `.zsh` from settings.

`ShellIntegration.setUpIntegration` prepares injection without editing the user's dotfiles:
- Bash: passes `--init-file <bundle>/codeedit_shell_integration.bash`.
- Zsh: creates temporary init scripts and sets `ZDOTDIR`/`USER_ZDOTDIR` so the user's files are sourced first.
- Environment flags: `CE_INJECTION`, `CE_SHELL_LOGIN`, `CE_ZDOTDIR`, `CE_DISABLE_HISTORY`.
- `-i` / `-l` arguments are added according to interactive/login settings.

Scripts shipped in `CodeEdit/ShellIntegration/`:
`codeedit_shell_integration.bash`, `codeedit_shell_integration_env.zsh`,
`codeedit_shell_integration_login.zsh`, `codeedit_shell_integration_profile.zsh`,
`codeedit_shell_integration_rc.zsh`.

### Terminal sessions and caching

- `UtilityAreaTerminal` is the model for one terminal: `id`, `url`, `title`, `terminalTitle`,
  `customTitle`, `shell`.
- `UtilityAreaViewModel.terminals` holds them; `selectedTerminals` is the visible selection.
- `TerminalCache.shared` keeps `CELocalShellTerminalView` objects alive outside the view tree, so
  switching tabs or collapsing the utility area does not kill the shell.
- `TerminalEmulatorView.makeNSView` reuses a cached view or starts a new process.
- `replaceTerminal(_:)` sends `SIGKILL` to the old shell pid, creates a new terminal with a new
  UUID, and drops the old cached view.
- `removeTerminals(_:)` removes cached views and updates selection.
- When a shell process terminates, the coordinator prints the exit code and removes the cached
  view (`TerminalEmulatorView+Coordinator.swift` lines 33-42).

### Terminal configuration

From `TerminalSettings`: shell, use login shell, shell integration, font (or editor font),
cursor style/blink, option-as-meta, theme background, dark appearance, and theme ANSI/cursor/
selection/text colors. Theme colors come from `ThemeModel`.

## Task execution

```mermaid
sequenceDiagram
    participant Toolbar as StartTaskToolbarButton
    participant TM as TaskManager
    participant AT as CEActiveTask
    participant V as CEActiveTaskTerminalView
    participant LP as SwiftTerm LocalProcess
    participant Shell as /bin/zsh -lic
    participant N as NotificationCenter / ActivityViewer

    Toolbar->>TM: executeActiveTask()
    TM->>TM: find CETask by selectedTaskID
    TM->>AT: existing? terminate + wait, else new CEActiveTask(task)
    AT->>N: post create task notification
    AT->>AT: status = running
    AT->>V: output view or new CEActiveTaskTerminalView
    V->>LP: startProcess(executable: shell, args: ["-lic", command], env, cwd)
    LP->>Shell: fork/exec with PTY
    Shell-->>V: output bytes
    V->>V: feed output into terminal buffer
    Shell-->>LP: exit
    LP->>V: processTerminated(exitCode)
    V->>AT: handleProcessFinished(terminationStatus)
    AT->>AT: map exit code to finished/cancelled/failed/stopped
    AT->>N: update + delete task notification
```

Key files:
- `Features/Tasks/Models/CETask.swift`
- `Features/Tasks/Models/CEActiveTask.swift`
- `Features/Tasks/Models/CETaskStatus.swift`
- `Features/Tasks/TaskManager.swift`
- `Features/TerminalEmulator/Views/CEActiveTaskTerminalView.swift`
- `Features/UtilityArea/DebugUtility/TaskOutputView.swift`
- `Features/ActivityViewer/*`

### Task model

`CETask` is a Codable `ObservableObject` with `id`, `name`, `target`, `workingDirectory`,
`command` and `environmentVariables`. It is persisted inside the workspace
`.codeedit/settings.json` through `CEWorkspaceSettingsData.tasks`. `fullCommand` prepends
`cd <workingDirectory> &&` when a working directory is set.

### TaskManager

`@MainActor final class TaskManager: ObservableObject` holds:
- `activeTasks: [UUID: CEActiveTask]`
- `selectedTaskID`, `taskShowingOutput`
- `workspaceSettings: CEWorkspaceSettingsData`
- a settings listener that keeps the selected task valid

Operations: `runTask`, `executeActiveTask`, `terminateActiveTask`, `suspendTask`, `resumeTask`,
`terminateTask`, `interruptTask`, `stopAllTasks`, `deleteTask`.

Re-running an active task terminates the old run and waits for status to leave `.running`
before starting again, to avoid a race with the asynchronous termination handler.

### Process and signals

`CEActiveTask` owns the terminal output view. `CEActiveTaskTerminalView`:
- Starts the shell with `-lic` and the task command.
- Appends task environment variables.
- Sets the working directory relative to the workspace URL.
- On termination calls `activeTask.handleProcessFinished(terminationStatus:)`.

Signal mapping:
- `suspend` → `SIGSTOP`
- `resume` → `SIGCONT`
- `terminate` → `SIGTERM`
- `interrupt` → `SIGINT`
- `waitForExit` → `waitid(P_PGID, pid, ...)`

Exit-code handling in `handleProcessFinished`:
- Shells add 128 to signal exit codes, so codes above 128 are reduced by 128.
- `0` → `.finished`, notification "Finished Running".
- `2` or `15` (SIGINT/SIGTERM) → `.notRunning`, notification "cancelled".
- `17` (SIGSTOP) → `.stopped`.
- Others → `.failed`, notification "Failed Running".

### Task output

Output is a SwiftTerm terminal buffer rendered by `CEActiveTaskTerminalView`, displayed through
`UtilityAreaDebugView`/`TaskOutputView`. It is not a plain text pipe. The task can therefore show
ANSI colors and progress output. `clearOutput` resets the terminal and feeds empty text.

### Task notifications

`CEActiveTask` posts `NotificationCenter` notifications named `.taskNotification` with a
dictionary payload (`id`, `action`, `title`, `message`, `isLoading`, `workspace`, `delay`).
`TaskNotificationHandler` and `ActivityViewer` consume them to show progress in the toolbar and
notification panel. On app quit, `TaskManager.stopAllTasks()` sends `SIGINT` to each running task.

## Terminal versus task cleanup

- Removing a terminal tab explicitly removes its cached view and can kill its shell.
- Closing a workspace nils `utilityAreaModel` but `TerminalCache` is a global singleton. No code
  was found that clears all cached terminal views on workspace close. Whether shells are
  reclaimed depends on view deallocation. Marked INFERRED RISK, not verified.
- Tasks are explicitly interrupted on app termination; terminals are not explicitly killed by
  `AppDelegate`.
