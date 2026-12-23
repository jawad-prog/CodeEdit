# 02 — CI Workflow Design

Workflow file: `.github/workflows/macos-m1-validation.yml` (created, not committed or run).

## Runner choice

`runs-on: macos-26`.

Evidence from the GitHub runner-images documentation checked 2026-12-23:
- `macos-26` is an available GitHub-hosted arm64 image.
- The macOS 26 image ships Xcode 26.x (26.6 default as of runner image 20261215).
- The project's scheme has `LastUpgradeVersion = 2610`, and the source uses macOS 26 APIs
  behind `#available(macOS 26, *)`.
- The `macos-15` image defaults to Xcode 16.4, which may not have the macOS 26 SDK needed to
  compile those symbols.

The workflow prints the actual OS, Xcode, Swift and Git versions so the run records what it used.
An optional `xcode_version` input can switch Xcode for compatibility checks.

## Trigger

`push` limited to `m1-git-process-hardening`, plus `workflow_dispatch`.

Why: GitHub documents that `workflow_dispatch` only triggers when the workflow file exists on the
default branch. This fork's default branch is `main`, and pushing the validation workflow there is
forbidden. A push restricted to the validation branch therefore starts exactly one run on the one
authorized push. The dispatch trigger remains for future use once the workflow exists on the
default branch.

`workflow_dispatch` inputs:

| Input | Type | Default | Purpose |
|---|---|---|---|
| `revision` | string | empty | SHA/ref to check out; empty uses the dispatched revision (`github.sha`) |
| `xcode_version` | string | empty | Optional `/Applications/Xcode_<version>.app` selection |
| `run_ui_tests` | boolean | false | Runs `CodeEditUITests` in a separate step |

## Permissions and safety

```yaml
permissions:
  contents: read
```

- No release, package, deployment or pull-request write permission.
- No production credentials, certificates or notarization.
- No source modification in the workflow.
- No `|| true` or failure suppression.
- Job timeout: 60 minutes.
- Concurrency group per ref; no cancellation of an in-progress validation.

## Steps

1. **Checkout** `actions/checkout@v4` with `ref: ${{ inputs.revision || github.sha }}` and
   `fetch-depth: 1`.
2. **Report toolchain**: `sw_vers`, `xcode-select -p`, `xcodebuild -version`, `swift --version`,
   `git --version`, `git rev-parse HEAD`, list `/Applications/Xcode*.app`, SHA-256 of
   `Package.resolved`.
3. **Select Xcode** only when the input is non-empty:
   `sudo xcode-select --switch "/Applications/Xcode_<version>.app"`.
4. **List project**: `xcodebuild -list -project CodeEdit.xcodeproj` to confirm schemes and targets.
5. **Resolve packages**:
   ```bash
   xcodebuild -resolvePackageDependencies \
     -project CodeEdit.xcodeproj -scheme CodeEdit
   ```
6. **Build for testing**:
   ```bash
   xcodebuild \
     -project CodeEdit.xcodeproj \
     -scheme CodeEdit \
     -configuration Debug \
     -destination 'platform=macOS' \
     -derivedDataPath "$RUNNER_TEMP/DerivedData" \
     -skipPackagePluginValidation \
     build-for-testing
   ```
7. **Unit/integration tests**:
   ```bash
   xcodebuild \
     -project CodeEdit.xcodeproj \
     -scheme CodeEdit \
     -configuration Debug \
     -destination 'platform=macOS' \
     -derivedDataPath "$RUNNER_TEMP/DerivedData" \
     -skipPackagePluginValidation \
     -testPlan CodeEditTestPlan \
     -only-testing:CodeEditTests \
     -resultBundlePath "$RUNNER_TEMP/UnitTests-<run>-<attempt>.xcresult" \
     test-without-building
   ```
8. **UI tests**, only when requested:
   same command with `-only-testing:CodeEditUITests` and a separate result bundle.
9. **Upload diagnostics** with `actions/upload-artifact@v4`, `if: always()`:
   `*.log`, `*.xcresult`, and `DerivedData/Logs/Test`.
10. **Summarize step outcomes** (`resolve`, `build`, `unit`, `ui`) with `if: always()`.

Every `xcodebuild` step uses `set -euo pipefail` and `tee` so logs are kept and the real exit
status is preserved.

## Failure classification

| Class | How it appears |
|---|---|
| Infrastructure | Checkout, runner setup, package download/resolution failure before compilation |
| Compilation | `Build application and test targets` fails |
| Unit/integration test | `Run unit and integration tests` fails after a successful build |
| UI test | `Run UI tests` fails when enabled |
| Signing/entitlement | Build or test-host launch errors; needs a separate signed run |
| Skipped/unvalidated | Tests skipped by the plan, UI tests not requested, interactive checks |

The job fails on any non-skipped step failure. Failures are never masked.

## Existing CI reuse

Reused conventions:
- Scheme `CodeEdit`.
- Test plan `CodeEditTestPlan`.
- `-skipPackagePluginValidation` because the project uses the SwiftLint build plugin.
- `xcodebuild`-based build/test, matching `.github/scripts/test_app.sh`.

Not reused:
- `tests.yml` and `lint.yml` run on `[self-hosted, macOS]`. This milestone explicitly requires
  GitHub-hosted macOS runners, and the hosted runner has no project signing certificate.
- `pre-release.yml` performs signing, notarization and release work, all out of scope.

## Signing and sandbox limitations

The hosted runner has no Developer ID certificate or provisioning profile. The build relies on
the project's local ad-hoc signing configuration (`CODE_SIGN_IDENTITY = "-"`, empty team). Passing
unit tests in that environment does **not** prove:
- signed-app sandbox behavior;
- app-group entitlements;
- security-scoped file access;
- Keychain access groups;
- Finder extension behavior.

Those remain interactive/signed validation items in `05-REMAINING-NATIVE-VALIDATION.md`.

## Cost

GitHub-hosted macOS runners consume macOS minutes, which may be paid or drawn from an account's
included quota depending on the plan and repository visibility. The workflow is manual to avoid
accidental consumption. UI tests increase runtime.

## Preconditions before the workflow can run

1. M1 changes must be committed on `m1-git-process-hardening`.
2. The branch must be pushed to `origin`.
3. The user must explicitly authorize the push and the workflow run.
4. GitHub Actions must have the workflow available on the default branch or the dispatch ref.

Until then, the workflow is only a prepared artifact and has no run URL or results.
