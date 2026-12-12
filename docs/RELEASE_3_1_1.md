# 3.1.1 release review

The target is Monday, December 14, 2026. If a blocker remains, review readiness
again as soon as it clears. Keep the publication guard until the owner approves
the exact package and all required checks are accounted for.

## Candidate

The [release PR](https://github.com/PSCHKLLR/flutter_true_time/pull/110) includes
refresh preservation (#94), deterministic alias handling (#95), portable timers
(#96), candidate selection (#97) and explicit release pushes (#99).
The restart fixture correction in #111 affects tests only.

- Reviewed [source](https://github.com/PSCHKLLR/flutter_true_time/commit/6d72283e0bc6cf6e7c5ffd86ccf7ef9964d4c5de) with 223 canonical inputs
- Source digest `cbfae34aea2f2532c0917f45aeb25dcfe14ad63573dc5a2700ed6e7b79f92590`
- [Frozen candidate](https://github.com/PSCHKLLR/flutter_true_time/actions/runs/48980018854/artifacts/16618593843) with [196 files](evidence/3.1.1-candidate-manifest.json), selected using Flutter 3.47.9 and Dart 3.13.7
- Candidate digest `ee9facc24faccbbdf0414040434c25096fc91f100d8dc4d26790ae3cc23bab97`

## Evidence

- [Six external consumers](evidence/3.1.1-archive-consumers.json) verified the same archive and resolved 3.1.1 from the extracted package. The [first Ubuntu 3.47.9 attempt](https://github.com/PSCHKLLR/flutter_true_time/actions/runs/48980018854/job/150650876984) hit a Maven Central HTTP 429. The [retry](https://github.com/PSCHKLLR/flutter_true_time/actions/runs/48980018854/job/150654866899) passed without changing the package.
- [Compatibility](evidence/3.1.1-hosted-compatibility.json) covered 17 jobs. Each artifact matched its GitHub checksum and the reviewed source fingerprint. The optional native read workflow was skipped.
- [Live Web](evidence/3.1.1-live-web.json) covered JavaScript and Wasm on both SDKs in Chrome. Offline reload returned unavailable.
- [Android API 35](evidence/3.1.1-android-emulator.json) covered two emulators. Both restored offline on the same boot and rejected the record after a reboot.
- [Registry check](evidence/3.1.1-registry-availability.json) found 3.1.0 as the latest version and no 3.1.1. Recheck before publication.
- Windows with Flutter 3.50.0 passed 395 package tests and three example tests. The pinned SDK results are in the hosted evidence.

## Android restart investigation

The [first candidate](https://github.com/PSCHKLLR/flutter_true_time/actions/runs/48978013661/job/150643894979)
failed during initial synchronization, before a record was written. The test
paired a constant UTC value with advancing monotonic samples. Controlled gaps
of 25 ms and 100 ms reproduced `noConsensus`. The original run did not log the
error code, so the exact cause remains unconfirmed. [PR #111](https://github.com/PSCHKLLR/flutter_true_time/pull/111)
aligned both sources to one synthetic UTC origin, retained the 10 ms uncertainty
and added a 100 ms regression. The revised candidate supersedes the first.

The earlier [same-boot empty record](https://github.com/PSCHKLLR/flutter_true_time/actions/runs/48969870382/job/150617997026)
remains unexplained. If it recurs, stop publication, preserve the logs and
investigate before reconsidering. A successful retry alone cannot clear it.

## Owner review

Review each gap separately. An exception requires explicit approval for this
version and digest. The recorded status stays pending or blocked.

| Gate | Evidence still needed and risk |
| --- | --- |
| `apple_xcode` | Verify both SDKs on the designated Apple silicon Xcode 27.2 host. Hosted builds leave that configuration unverified. |
| `apple_privacy_archive` | Inspect the final Apple archive for required privacy declarations and resources. Missing declarations could affect distribution. |
| `physical_lifecycle` | Verify sleep and resume on physical devices. Emulators cannot establish hardware clock continuity. |
| `persistence_native` | Complete [#89](https://github.com/PSCHKLLR/flutter_true_time/issues/89), including Android backup and unavailable storage and Linux reboot tests. Offline recovery remains uncertain in those cases. |
| `read_performance` | Measure latency and allocations on representative Android and iOS hardware. Mobile performance remains unverified. |
| `provenance_dependencies` | Review native dependencies, notices and redistribution rights for the candidate. Automated license collection leaves obligations unresolved. |
| `owned_repository_security` | Verify release access, tag controls and owner account settings. A successful build cannot establish who can publish. |

The separate `owner_archive_approval` gate must pass. Record explicit approval
for the candidate and any named exceptions following the [publication procedure](PUBLISHING.md#candidate-bound-publication-exceptions).
Any package byte change requires fresh approval. Publication also requires an
explicit instruction and a clean, updated `main` after the reviewed merge.
