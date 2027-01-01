# Changelog

## Unreleased

- Report `configurationConflict` when repeated `TrueTime.initialize()` calls change a source ID, including NTP hostname case. Existing IDs and saved anchors keep their exact spelling (#130).
- Keep initialization, resume sync, and scheduled diagnostics running after a transient monotonic sampling failure in an automatic poll. The engine reports `schedulingFailed` and retries at the normal interval with a fresh baseline (#101).

## 3.1.3

- Keep a ready anchor and its saved record when a refresh is already stale at publication. The refresh reports `staleRefresh` and follows the retry policy (#127).
- Count synchronous work in custom `TimeSource.query` implementations toward `sourceTimeout` and exclude late samples even when microtasks delay the timer (#126).
- Remove the obsolete Android library Gradle version. The Flutter package version remains in `pubspec.yaml` (#129).

## 3.1.2

- Reject blank source IDs for all configurations and empty clock domains when persistence is enabled. Valid source IDs and existing version-2 anchors remain unchanged (#98).
- Document Linux clock continuity limitations and recovery procedures for VM pauses, live migration, snapshot restoration and container checkpoint/restore (#88).
- Reject case-conflicting release candidate paths and verify staged file inventories and hashes before consumer testing (#100).
- Cancel superseded release candidate qualification runs for the same pull request while preserving independent runs (#102).

## 3.1.1

- Preserve the current anchor if refresh sampling fails and suppress success events and writes after continuity loss (#94).
- Resolve aliases independently of response order and exclude conflicting endpoint evidence from consensus (#95).
- Prevent long refresh, diagnostic and timeout intervals from firing immediately in browsers (#96).
- Verify release candidates with or without the development publication guard (#97).
- Keep unrelated annotated tags local during release pushes even when Git automatically follows tags (#99).

## 3.1.0

- Add a separately labeled `loadAdvisoryHint()` API for compatible saved UTC metadata without boot proof; hints never grant readiness or project current time (#84).
- Add explicit, serialized, anchor-only recovery for recognizable corrupt v2 records. Preserve unknown/ambiguous data, report sanitized outcomes, and disable Android broad reset and algorithm migration (#86).
- Add opt-in `MonotonicAnchorStore` protection against older comparable writes through one shared backend/isolate, with `storageStaleWrite` diagnostics and explicit cross-process limits (#85).
- Add an opt-in typed `restoreRejections` stream, preserving the 3.0 event enum, constructors, interfaces, and exceptional `storageFailed` behavior; suppress diagnostics from superseded attempts (#83).
- Expose engine persistence and secure-store recovery through named extensions to preserve existing implementations and application-owned members. Verify upgrades with published 3.0.0 consumer and saved-anchor fixtures.

## 3.0.0

- Exclude sources with unsupported projected uncertainty from consensus and report their failures without rejecting a healthy independent quorum (#49).
- Contain injected scheduler cancellation failures so synchronization, lifecycle transitions, and disposal can complete (#51).
- **Breaking:** Use opaque HTTPS source IDs and sanitize transport diagnostics. Existing HTTPS anchor evidence requires a fresh sync after upgrade (#59).
- **Breaking:** Require an explicit browser-visible `Age: 0` from cross-origin HTTPS time sources (#60).
- Continue waiting for a valid NTP reply after discarding invalid datagrams, within the original deadline (#61).
- Add an opt-in `retryBootEpoch()` API to recover boot evidence without discarding healthy live time (#53).
- Reject time samples whose monotonic pairing is ahead of receipt and identify the source without excluding a healthy alias (#50).
- Bind future publication exceptions to hash-verified owner approval for the exact version, candidate digest, and explicitly waived gates; preserve the historical 2.0.7 scope (#63).
- Pin external actions in the OIDC publication job and reconcile release documentation with the historical exception (#62, #54).

## 2.0.7

- Apply the owner's recorded-qualification exception only to 2.0.7 publication; preserve source integrity and all automated release builds/tests without changing pending evidence to passed.

- Reduce recurring Android Maven throttling with scoped, main-writer dependency caches, longer bounded 429 backoff, per-command summaries, and an offline warm-content probe (#43).
- Require full qualification and candidate approval before release tagging and upload; reject combined bump/publication and enforce the same preflight for direct tag workflows (#42).
- Reuse isolate-local native scratch and sampling watches while preserving reentrant reads, immutable snapshots, uncertainty, and shared-clock lifetime; add reproducible host/mobile performance fixtures. Representative mobile qualification for #10 remains pending.
- Start synchronization alongside restoration and expose fresh readiness before epoch/storage I/O completes, retaining bounded persistence waits and generation-safe restoration (#7).
- Publish foreground age/drift availability expiry without requiring reads, with independent cancellable scheduling for live/restored anchors and immediate resume resampling (#8).
- Bound persistence to one active and one newest pending complete record per shared backend; fail superseded saves explicitly while preserving backend ownership, load barriers, snapshots, and in-memory time (#9).
- Make release-branch preparation, PR checks, merge, and authorized publication from updated main the standard release flow; explain recovery of retained version commits after a rejected main push (#33).
- Test the latest stable published package on both pinned Flutter SDKs, with validated manual version overrides and separate advisory 2.0.0 coverage; keep publication consumers pinned to their exact release (#24).

## 2.0.6

- Use an O(n log n) endpoint sweep for consensus, enforce elapsed collection budgets even for immediate sources, yield during long collections, and reject more than 1,024 configured sources (#20).
- Reject unsupported uncertainty values and checked-sum/drift overflow; compute consensus endpoints exactly on native and web targets (#30).
- Deliver synchronous UDP receive failures with their original stack and release the owned socket/listener, including cancellation races (#31).
- Keep sync futures and lifecycle calls usable when scheduler registration throws; report `schedulingFailed` diagnostics and retry registration on later sync/resume (#32).
- Replace the UDP cancellation test's immediate ephemeral-port rebind with deterministic socket/listener ownership checks, a real leaking-socket negative fixture, and repeated macOS coverage (#22).
- Wait for both pub.dev version metadata and package indexing, and retry only exact-version visibility failures in clean consumers within bounded propagation budgets (#21).
- Keep rejected restore records from changing fresh-write sequences; validate the portable positive sequence range and wrap safely at its maximum while preserving writer ordering (#19).
- Return the same ready reading validated by `waitUntilReady()`, avoiding stale results across age or uncertainty expiry boundaries (#18).
- Avoid duplicate compatibility matrices on feature-branch pushes and release tags; cancel superseded standalone PR checks while preserving strict release validation (#23).
- Add a release command to preview or prepare version bumps and publish by pushing main before its annotated release tag.

## 2.0.5

- Derive release-tool versions from pubspec, reject mismatched manifests and Pub dry-run headers, and retain qualification requirements for stable and prerelease candidates (#6).
- Add tag-triggered pub.dev publishing with OIDC, strict compatibility checks, clean-consumer verification, and matching GitHub Releases. Display published version badges in the README.

## 2.0.4

- Share pending boot-epoch lookups between initialization and synchronization, retaining bounded waits and rejecting stale continuity-generation results (#4).

## 2.0.3

- Propagate clock sampling failures from readiness callbacks to the waiting caller with their original stack trace, and clean up the wait subscription (#5).

## 2.0.2

- Keep initialization, resume, and diagnostic polling working when an optional wall-clock reader fails; skip failed polls and reset their diagnostic baseline (#3).

## 2.0.1

- Fix unhandled operation errors from already-cancelled `CancellationSignal.race` and `withTimeout` calls while preserving synchronous cancellation and deadline cleanup (#2).

## 2.0.0

- **Breaking:** Rename `TrustedTime`, `TrustedTimeEngine`, `TrustedTimeConfig`, and `TrustedTimeException` to `TrueTime`, `TrueTimeEngine`, `TrueTimeConfig`, and `TrueTimeException`. Update type references and facade calls; imports and the version-2 persistence format stay the same.

## 1.0.0

- First stable release of the public Dart API and version-2 persistence format.

## 0.1.0-dev.1

First public prerelease on pub.dev, published 14 November 2026.

- Restore valid anchors during pending queries without replacing fresh network time.
- Preserve accepted quorum evidence at cycle deadlines while cancelling remaining work.
- Queue persistence for anchors accepted at the deadline and keep writes ordered after the sync returns.
- Verify saved native anchors across restart and bind release approval to the exact pub-selected files.
- Prevent unobserved NTP errors on pre-cancellation/send failure and normalize unknown provider evidence consistently.
- Add canonical tracked-source fingerprints, digest-bound release evidence, generated-file exclusions, and native restart qualification harnesses.

- Rename the new package and primary import to flutter_true_time; retain TrustedTime and the Flutter-independent core entry point.
- Include native clock precision and sampling overhead in uncertainty; use Windows QPC.
- Cancel built-in transports at deadlines/disposal and retain concurrency permits until underlying queries settle.
- Replace invalidated cycles on resume and pause automatic refresh while backgrounded.
- Add secure-storage opt-in, Android/Linux epoch providers, strict version-2 record validation, serialized writes, and restored readiness/origin.
- Compare source configuration by value and add informational foreground clock/timezone diagnostics.
- Add runnable six-platform hosts, regression tests, compatibility workflows, provenance notices, and fail-closed release checks.
- Platform qualification continues. NTS and OS background workers are deferred.
