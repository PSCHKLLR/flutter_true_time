# 3.1.0 release preparation

The compatible candidate preserves the published 3.0.0 event enum, TimeEvent
constructor/interface, external engine/store implementations, and app-owned
members. New persistence APIs use named extensions and an opt-in rejection
stream. Published VM and browser anchor fixtures restore with unchanged policy
and next-write sequence. See [upgrade notes](MIGRATION.md#version-310).

Prepared source: `a44cd145343583d6ec3c6d76dcec9af95fce63d9`.
Canonical source digest:
`70829ffa4e468775159983745d34d5abbf180c397a97b40b02f121d0925f909b`.

The frozen candidate selects 194 files with Flutter 3.47.9 / Dart 3.13.7.
Candidate digest:
`f6e076de94817e9a409149f75082c9889180951f0d04efc6f09ca40924df2c30`.
[Artifact](https://github.com/PSCHKLLR/flutter_true_time/actions/runs/48819789980/artifacts/16542030011)
and [per-file manifest](evidence/3.1.0-candidate-manifest.json).

## Executed validation

- All 17 pinned [compatibility jobs](evidence/3.1.0-hosted-compatibility.json)
  passed. Six core artifacts match the canonical source digest.
- Six [external archive consumers](evidence/3.1.0-archive-consumers.json)
  verified the frozen bytes, resolved 3.1.0, passed tests and built all platforms
  on both pinned SDKs.
- Four [live Chrome JS/Wasm cases](evidence/3.1.0-live-web.json) passed HTTPS,
  freshness/CORS, redirect/cancellation and offline-reload checks.
- Two [Android API 35 emulator instances](evidence/3.1.0-android-emulator.json)
  passed seed, offline restart and changed-boot rejection. Physical and Linux
  requirements in #89 remain open.
- Local validation passed 386 core/Flutter tests, 143 Chrome tests, two example
  tests, 53 release/metadata tests, and four archive-verification tests.
  Independent compatibility and archive-workflow reviews found no remaining
  blocking issues after the Android consumer configuration correction.

Retained run history records Maven Central 429 failures, an offline emulator,
and a cancelled unassigned macOS job; targeted retries passed.

## Publication prerequisites

Ten executed gates are recorded as passed in [the manifest](release_gates.json).
The following seven areas remain pending or blocked: designated Xcode
qualification, Apple privacy archive, physical lifecycle, native persistence,
representative read performance, dependency provenance, and owned-repository
account/security configuration. Build success does not qualify these areas.

On 12 December 2026, the owner approved this exact archive, explicitly waived
these seven areas for publication, and authorized continuing the protected
publication flow. The [hashed approval](evidence/3.1.0-owner-archive-approval.json)
binds the decision to version 3.1.0 and this candidate digest under the
[publication policy](PUBLISHING.md#candidate-bound-publication-exceptions).
The seven recorded qualification statuses remain pending or blocked. The root
publication guard is removed after this approval; the example remains private.
Upload still requires the complete strict CI and publication preflight.
