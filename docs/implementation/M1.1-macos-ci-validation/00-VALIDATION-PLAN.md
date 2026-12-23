# 00 — Validation Plan

Milestone: M1.1 independent review and macOS CI validation
Repository: `/home/jawad/Desktop/Projects/CodeEdit`
Branch: `m1-git-process-hardening`
HEAD: `fa2aebd86373211c78626074b53ab75010767575`
Host: Linux, no Swift or Xcode.

## Objective

Independently review the uncommitted M1 Git process-hardening changes, prepare a GitHub-hosted
macOS validation workflow, and verify the changes by compilation and tests **if and when**
execution is authorized.

## Constraints

- No commit, push or CI run without explicit authorization.
- No M2 or later work.
- No LSP, installer, document-lifecycle, terminal or task redesign.
- No dependency updates or broad refactors.
- No fabricated build/test results.

## Planned stages

| Stage | Work | Status |
|---|---|---|
| 1 | Independent M1 code review | Complete (source-level) |
| 2 | Inspect existing CI, schemes, test plans, scripts | Complete |
| 3 | Prepare `macos-m1-validation.yml` | Complete (not run) |
| 4 | M1 regression test coverage | Extended statically; not executed |
| 5 | Authorization for commit/push/CI | **Pending** |
| 6 | CI failure resolution | Blocked until stage 5 |
| 7 | Native validation limitations | Documented as not tested |

## Deliverables

- `00-VALIDATION-PLAN.md`
- `01-INDEPENDENT-CODE-REVIEW.md`
- `02-CI-WORKFLOW-DESIGN.md`
- `03-BUILD-AND-TEST-RESULTS.md`
- `04-FIXES-AND-REGRESSIONS.md`
- `05-REMAINING-NATIVE-VALIDATION.md`
- `06-FINAL-HANDOVER.md`

## Completion status

- M1 implementation complete: yes, subject to compilation.
- M1 automated macOS validation passed: **no**; not executed.
- M1 native interactive validation passed: **no**; not executed.

The milestone is **BLOCKED** on authorization and a macOS CI run.
