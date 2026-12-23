# MASTER INDEX — Engineering Readiness

Milestone 1 documentation for CodeEdit at `fa2aebd8` (`main`).
Repository state: unchanged. Only `docs/` files were added.

## Reading order

1. `00-EXECUTIVE-ASSESSMENT.md` — verdict, top risks, what was and was not validated.
2. `01-VALIDATED-FINDINGS.md` — prior findings re-checked, with corrections.
3. `08-RISK-REGISTER.md` — prioritized issue register.
4. `09-IMPLEMENTATION-ROADMAP.md` — dependency-aware plan.
5. `10-MACOS-VALIDATION-RUNBOOK.md` — how to validate on macOS.

Then read by subsystem:

| File | Contents |
|---|---|
| `02-LSP-READINESS.md` | Capability-by-capability classification, lifecycle, races, registry gap |
| `03-GIT-AND-PROCESS-SECURITY.md` | Every Git shell path, interpolation sources, scenarios, safe approach |
| `04-DOCUMENT-LIFECYCLE.md` | Save/close/quit/restoration races and data-loss matrix |
| `05-LANGUAGE-SERVER-INSTALLATION.md` | Registry→install→settings→LSPService flow and exact break point |
| `06-MACOS-RUNTIME-VALIDATION.md` | What is statically established vs what needs a real Mac |
| `07-TEST-COVERAGE-GAPS.md` | Existing tests, missing tests, suitable unit/integration/UI tests |

## Evidence legend

| Label | Meaning |
|---|---|
| Verified through source inspection | Directly read in the repository or pinned dependency source |
| Verified through existing tests | Covered by a test that exists in the repo (not necessarily run here) |
| Verified through runtime execution | Observed on a running app; **none in this milestone** |
| Inferred | Strongly supported by source/API semantics but not observed |
| Not yet verified | No evidence beyond plausibility |

No runtime execution of CodeEdit occurred. The host is Linux without Swift or Xcode.

## Issue identifiers

| Prefix | Meaning |
|---|---|
| `RSK-xx` | Risk register entry in `08-RISK-REGISTER.md` |
| `DL-xx` | Document lifecycle finding in `04-DOCUMENT-LIFECYCLE.md` |
| `LSP-xx` | LSP finding in `02-LSP-READINESS.md` |
| `RT-xx` | Runtime validation item in `06-MACOS-RUNTIME-VALIDATION.md` and `10-MACOS-VALIDATION-RUNBOOK.md` |
| `SEC-x` | Security finding in `docs/system-understanding/16-security-and-entitlements.md` |

## Scope statement

This milestone was READ-ONLY. No Swift source, Xcode project, dependency, build setting, test or
entitlement was changed. No implementation was started.
