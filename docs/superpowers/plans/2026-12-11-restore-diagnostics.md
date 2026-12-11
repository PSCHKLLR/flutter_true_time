# Restore diagnostics implementation plan

**Goal:** Implement issue #83 and assess the higher-priority qualification work in #89.

**Spec:** GitHub issues #83 and #89; ARCHITECTURE.md; SECURITY.md.

**Architecture:** Add a nullable typed reason to TimeEvent and a restoreRejected kind. Keep storageFailed for read/decode/deadline failures. Validate in a documented order and emit only for a current, unsuperseded restore. Never expose stored values or exception text. Keep the existing bounded startup budget and concurrent synchronization.

**Tech stack:** Dart core, Flutter secure storage, deterministic injected tests.

## Constraints and review focus

- No trust relaxation, deletion, system-time substitution, or qualification promotion.
- Empty storage and superseded/disposed attempts emit no rejection.
- Decode and storage errors remain distinguishable; unsupported integer schema versions are distinct from malformed versions.
- Snapshot calls may invalidate continuity; recheck generation afterward.
- Rejected records cannot advance the save sequence.

## Task 1: Restore diagnostics

- [x] Add failing offline tests for every reason, precedence, redaction, empty storage, deadline, sequence preservation, and startup races.
- [x] Add RestoreRejectionReason and TimeEvent.restoreReason; classify store read, schema/decode, and ordered validation failures.
- [x] Preserve storageFailed compatibility for exceptional failures and suppress obsolete diagnostics.
- [x] Document reason precedence and compatibility in README, specification and CHANGELOG.
- [x] Run targeted tests, full core/facade regressions, format and analysis; obtain independent review.
- [ ] Open a PR, verify CI, and merge using the previous workflow.

## Task 2: Qualification availability

- [x] Check Android and Linux availability: no connected devices; one local emulator profile; no usable WSL distribution.
- [x] Confirm additional hardware availability: owner reports no additional devices.
- [x] Preserve historical qualification evidence and document exactly which checks remain blocked. Do not close #89 or mark unexecuted checks passed.

## Execution ledger

## Task 3: Next executable P2 (#85)

- [x] Add failing tests for a stored newer record, two callers, equal points, rollover, incomparable evidence, read/decode failures, and caller timeout.
- [x] Add opt-in MonotonicAnchorStore using the existing serialized slot across read/compare/write. Retain default latency and behavior.
- [x] Test engine diagnostics/live readiness and document cost, equal/incomparable policy, and unsupported cross-process writers.
- [x] Run full regressions and review before PR/CI/merge.

Validation: 331 core/facade tests, 2 example tests, and 35 new-suite Chrome tests passed locally on Dart 3.14.0. Targeted analysis of lib/test/test_flutter/tool and formatting passed. Full Flutter analysis reports only the two existing example Material import deprecations. Independent read-only review found no actionable issues. The required pinned SDK/platform CI lanes remain authoritative for their environments.

Ruling: #89 requires unavailable hardware. Also implement the next independent P2 (#85), rather than claiming qualification completion. A portable read/write pair is safe only under cooperative single-object ownership; make it opt-in to avoid changing default write latency or turning existing read failures into save failures.

Ruling: Follow the existing issue implementation plans and previous implementation/test/review/CI/merge flow without an additional design approval round, as requested. #83 is the oldest P2 and a prerequisite for #84/#86. #89 cannot be completed with the available environments.
