# 16 — Security and Entitlements

Status: VERIFIED from entitlements, build settings and source. Impact statements are reasoned (INFERRED) where no runtime test was possible.

## Entitlements

`CodeEdit/CodeEdit.entitlements`:

| Entitlement | Value | Meaning |
|---|---|---|
| `com.apple.security.app-sandbox` | true | App Sandbox enabled |
| `com.apple.security.files.user-selected.read-write` | true | Files/folders chosen through open/save panels are readable and writable |
| `com.apple.security.files.bookmarks.app-scope` | true | App-scoped security-scoped bookmarks may be used |
| `com.apple.security.network.client` | true | Outgoing network connections (GitHub/GitLab/Bitbucket APIs, Sparkle, registry download) |
| `com.apple.security.application-groups` | `app.codeedit.CodeEdit.shared`, `$(TeamIdentifierPrefix)` | Shared container with the Finder extension |

`OpenWithCodeEdit/OpenWithCodeEdit.entitlements`: the same application groups only.

The second app-group value (`$(TeamIdentifierPrefix)` alone) is unusual: app group identifiers normally look like `group.` or a team-prefixed reverse-DNS string. Whether this resolves to a valid group is INFERRED/UNKNOWN; the first value is the one used in code.

Despite the bookmark entitlement, `grep` found no calls to `bookmarkData`, `startAccessingSecurityScopedResource` or any security-scoped bookmark code. The entitlement is present but unused in this checkout. Persisted access across launches therefore relies on AppKit document restoration or user re-selection. Marked VERIFIED for the absence; the runtime consequence is INFERRED.

## Build-time security settings

From `project.pbxproj`:
- `ENABLE_APP_SANDBOX = YES`
- `ENABLE_HARDENED_RUNTIME = YES`
- `RUNTIME_EXCEPTION_ALLOW_JIT = YES`
- `RUNTIME_EXCEPTION_DISABLE_LIBRARY_VALIDATION = YES`
- `DEVELOPMENT_TEAM = ""`
- Debug/local: `CODE_SIGN_IDENTITY = "-"` (ad-hoc)
- Release: `CODE_SIGN_IDENTITY = "Apple Development"` with macOS identity `-` in the checked-in configuration.

Hardened Runtime is on, but library validation is disabled and JIT is allowed. This is common for developer tools that run JIT-based language servers, but it weakens the hardened-runtime guarantees. Distribution CI re-signs with a real certificate (see `17-build-and-distribution.md`).

No `com.apple.security.cs.allow-unsigned-executable-memory` or `disable-executable-page-protection` entitlements were found.

## Code execution capabilities

CodeEdit deliberately executes code:

| Mechanism | What runs | Input source | Sandbox implications |
|---|---|---|---|
| `ShellClient` | `/bin/zsh -lic "<command>"` | Git commands, built by app | Child process inherits sandbox |
| Terminal | user's shell (`bash`/`zsh`) in a PTY | User typing | Arbitrary user commands by design |
| Tasks | `/bin/zsh -lic "<task command>"` | `.codeedit/settings.json` | Arbitrary commands by design |
| Language servers | configured binary + args | Developer settings / registry | Runs as child process |
| Finder extension | none (only writes defaults and opens app) | Finder selection | App extension sandbox |

Task commands are user-authored and intentionally arbitrary. The security boundary is the user's own workspace file: opening an untrusted project with a malicious `.codeedit/settings.json` could define a task, but tasks are only executed when the user presses Start. There is no automatic task execution found.

### Shell construction risks

Git commands are strings interpolated into a shell:

- `GitClient.generateCommand`: `cd "\(directoryURL...)";git \(command)`.
  `escapedDirectory()` only escapes `"` and wraps in double quotes
  (`String+Escaped.swift`). Inside double quotes, zsh still expands `$`, backticks and `\`.
  A workspace path containing those characters can alter the command.
- Branch names, remote names/locations and commit SHAs are interpolated unquoted in several
  commands (`branch -d \(branch.name)`, `branch -m \(old) \(new)`,
  `remote add \(name) \(location)`, `diff-tree ... \(commitSHA)`).
  Git ref names forbid spaces and some characters but not all shell metacharacters.
- File paths are wrapped in single quotes (`add '\(path)'`, `restore '\(path)'`), but a single
  quote inside a path is not escaped.

These are real injection surfaces if repository-controlled strings (branch names, remotes) or
paths contain shell syntax. No exploit was attempted. Severity depends on what a user opens.
Recommendation for a future fix: use `Process` with an argument array instead of a shell string,
or robust single-quote escaping.

## Credentials and secrets

- Source-control personal access tokens are stored in the Keychain through `CodeEditKeychain`.
- The keychain key is currently `github_<username>_enterprise` for every provider
  (`AccountsSettingsSigninView.swift` line 228), so different providers/usernames can collide.
- `FeedbackModel` reads the first Git account's token from the Keychain to create GitHub issues.
- SSH **public** keys are stored in settings JSON. The UI validates them with an
  `ssh-rsa|dss|ed25519` regex.
- No private keys, signing certificates or OAuth client secrets are stored in the repository.
  OAuth configuration types take the client token/secret as initializer parameters; no hard-coded
  values were found.
- Git operations do not receive the stored API tokens. They rely on the user's git credential
  helper/SSH agent.
- No token logging was found.

## Network

Outgoing network is allowed. Endpoints used:
- `api.github.com`, `github.com` (updates, registry, APIs)
- `gitlab.com` and configured self-hosted servers
- `bitbucket.org` and configured servers
- `mason-org/mason-registry` release downloads
- Package managers (`npm`, `cargo`, `pip`, `go`, `gem`) during language-server install
- Sparkle appcast URLs

No certificate pinning was found; standard `URLSession` trust evaluation applies.

## Extension security

- Finder Sync is a system-managed app extension with app-group access.
- ExtensionKit extensions are separate processes hosted over XPC.
- `ExtensionDiscovery` writes to Apple's LaunchServices election database to auto-enable/approve extensions. This is a sensitive operation on a system database and is caught/printed on failure. It is a development convenience but a notable privilege.
- `CodeEditKit` declares extension entitlements (`.workspace`, `.currentfile`), but app-side enforcement was not fully traced. UNKNOWN.

## Keychain

`CodeEditKeychain` uses `kSecClassGenericPassword`, optional access groups, and access options. It is a straightforward Security-framework wrapper with an `NSLock`. Items are accessible when unlocked by default.

## Privacy

`Info.plist` contains no `NS*UsageDescription` keys (camera, microphone, contacts, etc.), consistent with the app not using those resources. Notifications use `UserNotifications` without a usage-description string.

## Findings summary

| ID | Severity | Finding |
|---|---|---|
| SEC-1 | Medium | Shell-string construction for Git commands with insufficient escaping (paths, branch/remote names) |
| SEC-2 | Medium | Hardened Runtime with library validation disabled and JIT allowed |
| SEC-3 | Low/Medium | Keychain key is provider-independent, risking token collisions/misassociation |
| SEC-4 | Low | Bookmark entitlement present but unused; workspace access restoration may be incomplete |
| SEC-5 | Low | Extension auto-activation writes to a system LaunchServices database |
| SEC-6 | Informational | Tasks and terminals execute arbitrary user commands by design |
| SEC-7 | Informational | App-group entitlements include a bare team-prefix string of uncertain validity |

No secrets are reproduced in this documentation.
