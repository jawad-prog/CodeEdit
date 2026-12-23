# 17 — Build and Distribution

Status: VERIFIED from `project.pbxproj`, `Package.resolved`, scheme files and CI workflows.

## Project shape

- `CodeEdit.xcodeproj` with four targets: `CodeEdit`, `OpenWithCodeEdit`, `CodeEditTests`,
  `CodeEditUITests`.
- Two shared schemes: `CodeEdit.xcscheme`, `OpenWithCodeEdit.xcscheme`.
- Five build configurations: `Alpha`, `Beta`, `Debug`, `Pre`, `Release`.
- The main target uses Xcode's `PBXFileSystemSynchronizedRootGroup`, so files under `CodeEdit/`,
  `CodeEditTests/`, `CodeEditUITests/` and `OpenWithCodeEdit/` are included by directory rather
  than individually listed.
- Deployment target: macOS 14.0.
- `SDKROOT = macosx`.
- `SWIFT_VERSION = 5.0`.
- `GENERATE_INFOPLIST_FILE = NO`; explicit `CodeEdit/Info.plist` and
  `OpenWithCodeEdit/Info.plist`.
- `ENABLE_HARDENED_RUNTIME = YES`, `ENABLE_APP_SANDBOX = YES`.
- `DEVELOPMENT_TEAM` is empty in the repository; local builds are ad-hoc signed.

## Dependencies

Declared in `project.pbxproj` and resolved by Xcode's SwiftPM integration. The pins are in
`Package.resolved`. There is no root `Package.swift`. Opening the project triggers resolution;
`-skipPackagePluginValidation` is used in CI because of the SwiftLint build plugin.

## Build configurations and xcconfig

Each configuration maps to a file in `Configs/`:

| Configuration | xcconfig | App icon | Version postfix |
|---|---|---|---|
| Debug | `Debug.xcconfig` | `AppIconDev` | `-dev` |
| Alpha | `Alpha.xcconfig` | `AppIconAlpha` | `-alpha` |
| Beta | `Beta.xcconfig` | `AppIconBeta` | `-beta` |
| Pre | `Pre.xcconfig` | `AppIconPre` | `-pre` |
| Release | `Release.xcconfig` | `AppIcon` | none |

`CE_COPYRIGHT` is also set there. The xcconfigs do not contain bundle IDs or signing identities; those are in the project.

Version:
- `CFBundleShortVersionString = 0.3.6`
- `CFBundleVersion = 47`
- `CURRENT_PROJECT_VERSION = 47`
- Marketing version is explicitly "Change in Info.plist" in build settings, so `Info.plist` is authoritative.
- CI uses `xcrun agvtool` for build/version bumps.

## Build phases

1. Swift compilation (synchronized groups).
2. `Add TODO/FIXME as warnings` run-script: greps Swift sources and emits Xcode warnings.
3. `Mark // swiftlint:disable:all as errors` run-script: forbids blanket lint disabling.
4. SwiftLint build plugin from `SwiftLintPlugin` (when package plugins are validated).
5. Embed Foundation Extensions: copies `OpenWithCodeEdit.appex` into the app.
6. Link binary with libraries (SwiftPM products).
7. Resources: assets, `DefaultThemes`, `ShellIntegration` scripts, localization, `default_keybindings.json`.

`ENABLE_USER_SCRIPT_SANDBOXING = YES` is set for Release project configurations, so run-script phases must behave under Xcode's script sandbox.

## How a developer builds and runs

Prerequisites (VERIFIED from project metadata, INFERRED for exact Xcode version):
- macOS 14 or newer.
- A recent Xcode that can open the project (`LastUpgradeVersion = 2610` in the scheme, indicating Xcode 26.1-era tooling).
- Network access for SwiftPM resolution on first build.

Steps:
1. Open `CodeEdit.xcodeproj` in Xcode.
2. Let SwiftPM resolve packages.
3. Select the `CodeEdit` scheme and "My Mac".
4. Build and run (⌘R).

The test action uses `CodeEditTestPlan.xctestplan`.

Command-line build (as CI does):

```bash
xcodebuild \
  -scheme CodeEdit \
  -destination "platform=OS X,arch=arm64" \
  -skipPackagePluginValidation \
  clean test
```

The release workflow archives with configuration `Pre`:

```bash
xcodebuild -scheme CodeEdit -configuration Pre \
  -derivedDataPath "$RUNNER_TEMP/DerivedData" \
  -archivePath "$RUNNER_TEMP/CodeEdit.xcarchive" \
  -skipPackagePluginValidation \
  DEVELOPMENT_TEAM=$APPLE_TEAM_ID archive
```

## CI/CD workflows (`.github/workflows/`)

| Workflow | Trigger | What it does |
|---|---|---|
| `CI-pull-request.yml` | PR to main, manual | Calls lint then tests |
| `lint.yml` | manual / reusable | `swiftlint --reporter github-actions-logging --strict` on self-hosted macOS |
| `tests.yml` | manual / reusable | Version-number check + `test_app.sh arm` on self-hosted macOS |
| `CI-pre-release.yml` | manual | Lint, test, pre-release deploy, release drafter |
| `pre-release.yml` | manual / reusable | Archive, sign, DMG, notarize, dSYM upload, Sparkle appcast, draft release |
| `appcast.yml` | manual | Builds Jekyll appcast site and publishes to `gh-pages` |
| `release-drafter.yml` | manual / reusable | Drafts GitHub release notes |
| `CI-release-notes.yml` | release created/edited/deleted | Triggers Vercel deployment |
| `CI-bump-build-number.yml` | manual | `agvtool next-version`, commits a build-number PR |
| `issue.yml`, `add-to-project.yml` | issues | Labeling and project automation |

`tests.yml` runs on `[self-hosted, macOS]`, not GitHub-hosted runners. Forked PRs cannot run it without the runner infrastructure.

## Signing, notarization, packaging

From `pre-release.yml`:
1. Import Developer ID and Mac Installer certificates into a temporary keychain from secrets.
2. Archive the app.
3. Manually re-sign nested frameworks (`CodeEditKit`, `CodeLanguages_Container`, `Sparkle` with `--deep`), the Finder extension with its entitlements, and the app, using `codesign --options=runtime`.
4. Create a DMG with `create-dmg`, a background image and an Applications link.
5. Notarize with `xcrun notarytool` stored credentials.
6. Upload dSYMs as an artifact.
7. Generate a Sparkle appcast with `generate_appcast` and an EdDSA key from secrets.
8. Publish a draft GitHub release with the DMG and `appcast.xml`.

The app's `Info.plist` has:
- `SUFeedURL = https://github.com/CodeEditApp/CodeEdit/releases/latest/download/appcast.xml`
- `SUPublicEDKey` (public EdDSA key)
- `SUEnableInstallerLauncherService = true`
- `SUEnableJavaScript = true`

`SoftwareUpdater` additionally queries the GitHub API for the latest release tag and points Sparkle at that release's `appcast.xml`. It allows the `dev` channel unconditionally (with a TODO to gate pre-releases).

`AppCast/` is a Jekyll site that renders `appcast.xml` from `_includes/appcast.inc`, with a custom Liquid filter extracting the Sparkle signature from the release body. It is published to `gh-pages` by `appcast.yml`.

## Reproducibility notes

- SwiftTerm is pinned to a branch (`codeedit`) with a revision, not a semantic version.
- Code signing depends on external secrets and a self-hosted macOS runner.
- The checked-in project does not build on Linux or Windows.
- The app version is duplicated between `Info.plist` and build settings (`CURRENT_PROJECT_VERSION`), with `Info.plist` authoritative for marketing version.
