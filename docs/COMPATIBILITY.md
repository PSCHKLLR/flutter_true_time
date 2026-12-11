# Compatibility targets and evidence

Windows core and desktop CI use the explicit `windows-2025`/Visual Studio 2022 runner and ensure the Flutter setup action has `unzip`. The protected check names retain their historical `windows-latest` matrix label; runner logs identify the actual image. This avoids implicit migration to the newer Visual Studio image and does not promote qualification gates.

Advisory saved hints use shared Dart checks on every platform and retain the existing trusted restoration policy. Explicit secure-store recovery is tested through fake method-channel backends for scoped deletion, preservation, and write races. The [pinned native-source audit](SECURE_STORE_RECOVERY.md) distinguishes observable error shapes from device qualification; it claims no new native behavior pass. No extra hardware is required to validate these conservative Dart decisions, and no qualification gate is promoted.

Version 2.0.0 renames the facade, engine, configuration, and exception types to `TrueTime`, `TrueTimeEngine`, `TrueTimeConfig`, and `TrueTimeException`. Versions through 1.0.0 use the `TrustedTime` names. Existing platform qualification evidence predates this breaking rename; local regression tests do not qualify unexecuted platform lanes.

The shared Dart readiness path returns the same reading it validated as ready on every platform, including at age and uncertainty boundaries. This correction does not change platform support or establish physical-device qualification; see the [readiness contract](SPECIFICATION.md#state-and-synchronization).

Concurrent startup is shared Dart behavior. Core regressions cover blocked epoch/load operations, fresh readiness before persistence, restoration/network races, late-generation rejection, bounded waits, and disposal. Injected tests do not qualify physical storage or network latency.

Restore rejection diagnostics and the opt-in MonotonicAnchorStore are shared Dart behavior. Offline tests cover typed reason precedence/redaction, obsolete attempts, sequence preservation, comparable stale-write rejection, caller timeout, and equal/incomparable records. The write guard supports only cooperative use of one shared backend object in one isolate and adds a read per actual save. No cross-process atomicity or new native qualification is claimed. Issue #89 remains open for the Android backup/storage-recovery and Linux changed-boot evidence described in [device qualification](DEVICE_QUALIFICATION.md#native-persistence-harness).

Native scratch/watch reuse preserves the existing platform clock domains, conversions, uncertainty formula, and conservative fallback. Tests cover reentrant scratch isolation, failure cleanup, immutable snapshots, isolate-send rejection, and shared-clock disposal. [Native read performance](NATIVE_READ_PERFORMANCE.md) separates host AOT observations from Android emulator/iOS simulator debug execution. On 3 December 2026, the owner removed physical-device measurements from #10's closure requirements because no devices are available. Physical testing is skipped for that issue, not passed; unrelated platform qualification remains unchanged.

Foreground availability expiry uses the shared injected scheduler on all platforms. Core and Chrome lanes cover age/drift equality boundaries, restored anchors, resync, lifecycle cancellation, sampling changes/failures, and long-delay checkpoints. These deterministic checks do not qualify OS background delivery or physical-device timer behavior.

Consensus scaling, source-count validation, starved-timer deadline handling, and exhaustive interval-oracle regressions run in core lanes and Chrome on both pinned SDKs. The 1,024-source limit applies to all platforms. [Windows AOT scaling measurements](CONSENSUS_PERFORMANCE.md) describe host observations, not mobile latency or a real-time deadline qualification.

Checked uncertainty arithmetic and exact consensus intervals share a portable maximum of 2^53 - 1 microseconds. Overflow, drift, restore, and scheduler-registration regressions run in the core lanes and Chrome on both pinned SDKs. Native ownership tests also cover synchronous receive failure, original stack propagation, and cancellation races. These checks do not add platform or physical-device qualification; see the [uncertainty contract](SPECIFICATION.md#anchor-and-uncertainty) and [scheduling failure behavior](SPECIFICATION.md#lifecycle-and-diagnostics).

Source-specific projection overflow is isolated in the shared Dart consensus
path. An invalid common reference or an insufficient healthy quorum still
fails synchronization.

Receipt validation rejects future monotonic pairings before source deduplication
on every platform; a valid alias can still contribute once. Injected clock
regressions exercise this shared Dart path without adding device qualification.

HTTPS source IDs and transport diagnostics omit the configured request URI
on native and Web. Previously stored HTTPS policy evidence requires fresh
synchronization once after this identity change.

Cross-origin browser HTTPS sources require a CORS-visible Age: 0 header.
The focused source tests run in Chrome with Dart compiled to JavaScript and
WebAssembly. Native sources still accept an absent Age header.

Explicit boot-epoch retry is available through the engine and Flutter facade.
It can recover evidence only on a clock and provider combination that supports
verified boot continuity.

Cancellation failures from injected refresh, diagnostic, and expiry tasks
are contained in the shared engine. Stale callbacks cannot resume cancelled
maintenance, and disposal still releases pending work.

Persisted sequences use the same bounded exact integer range on native and JavaScript targets. The sequence regressions run in the core SDK/OS lanes and in Chrome on both pinned SDKs. Older version-2 records above `AnchorRecord.maxSequence` are rejected and require fresh synchronization; see the [persistence contract](SPECIFICATION.md#persistence-and-restart-policy).

The bounded persistence queue is shared Dart code on all platforms. Core and Chrome lanes on both pinned SDKs cover stalled-backend coalescing, explicit superseded-call failures, load barriers, snapshots, shared engines, and late-failure ownership. These injected-backend tests do not establish physical storage or cross-process qualification.

Native NTP cleanup tests assert socket closure and listener cancellation through injected DNS/bind transports, including late setup results and queued receive events. A negative fixture retains a real OS socket to verify that the ownership assertions detect a leak. Loopback tests verify that invalid replies leave the query open until valid evidence or the original deadline. Loopback protocol/cancellation tests remain separate and do not depend on immediate ephemeral-port reuse. The full suites run on Windows, Linux, and macOS on both pinned SDKs; macOS additionally repeats the focused ownership/loopback suites five times per lane. These host checks do not establish physical-device qualification.

Android and iOS jobs block the compatibility workflow on failure. Hosted iOS jobs build for the simulator and for devices without signing on both pinned Flutter SDKs. The manual Xcode 27.2 workflow provides additional iOS qualification, with its macOS build reported as advisory. Shared core, desktop, and Web checks are advisory in CI. Published-package current-release consumers fail their workflow on error; the separate historical 2.0.0 consumers remain advisory. Both use Flutter 3.41.0 and 3.47.9. Reusable publication consumers require the exact release version and all must pass. See the [version selection policy](PUBLISHING.md#published-package-smoke-coverage). These workflow policies do not establish unexecuted qualification evidence.

Standalone compatibility runs cover PRs (including forks), pushes to `main`, and manual requests. Feature-branch pushes and release tags do not start standalone matrices. Release tags use the publishing workflow's strict reusable matrix, where every job is required before upload. Only superseded standalone PR runs are cancelled. See the [event coverage and concurrency policy](PUBLISHING.md#compatibility-event-coverage).

The [release manifest](release_gates.json) records the qualification status for its source digest. See [device qualification](DEVICE_QUALIFICATION.md) for virtual, physical, and live-network procedures.

## Historical first-prerelease matrix

The matrix records qualification from before the physical lifecycle waiver for
the first public prerelease, `0.1.0-dev.1`. See the [published prerelease](https://pub.dev/packages/flutter_true_time/versions/0.1.0-dev.1) and [first-release validation](VALIDATION.md).

| Lane | Pinned target | Historical evidence |
| --- | --- | --- |
| Minimum SDK | Flutter 3.41.0 / Dart 3.11.0 | Formatting, analysis, core and facade tests, and example tests passed on Windows, Linux, and macOS. |
| Current SDK | Flutter 3.47.9 / Dart 3.13.7 | Formatting, analysis, core and facade tests, and example tests passed on Windows, Linux, and macOS. |
| Android baseline | AGP 8.11.1 / Gradle 8.14 / Kotlin 2.2.20 / JDK 17 | APK and AAB build qualification. |
| Android current | AGP 9.1.0 / Gradle 9.3.1 / Kotlin 2.4.0 / JDK 17 | APK and AAB build qualification. |
| Android built-in Kotlin | AGP 9.1.0 / Gradle 9.3.1 / Kotlin compiler 2.4.0 / JDK 17; no legacy plugin | APK/AAB passed; compiler alignment is in settings classpath |
| Apple | Xcode 27.2 / Apple silicon, both SDKs; iOS 15+, macOS 12+ | Blocked; no Mac or archive/device evidence |
| Windows | x64 / QPC, both SDKs | Both hosted release builds passed. Native suspend and storage qualification remain open. |
| Linux | x64 / BOOTTIME, both SDKs | Both hosted release builds passed. Native suspend, keyring, and epoch qualification remain open. |
| Web | JS/WASM on both SDKs | All four release builds passed live HTTPS/CORS and offline reload in Chrome. |
| Read performance | Representative release-build latency and allocations | Windows AOT and browser latency and allocation measurements are recorded. Representative mobile measurements remain open. |

## Platform behavior

Android API 24 remains the floor. The package bridge uses Java 17; Kotlin versions describe example hosts. Modern typed AGP extension configuration and compilerOptions replace deprecated DSL accessors. Built-in Kotlin alignment upgrades the AGP runtime compiler without applying the legacy Android Kotlin plugin; no dependency-validation bypass was used. [Android runtime KGP guidance](https://developer.android.com/build/releases/agp-9-0-0-release-notes#runtime-dependency-on-kotlin-gradle-plugin)

The restart table describes the implemented default policy. Physical sleep/resume and restart behavior remain unqualified. The recorded Android API 35 emulator runs cover same-boot restore and reboot rejection. Representative Android and iOS release-build read measurements on physical devices remain pending. [Android emulator evidence](evidence/3.0.0-virtual-native-and-provenance.json) · [Device qualification procedure](DEVICE_QUALIFICATION.md)

| Platform | Restore after app restart by default |
| --- | --- |
| Android | Only matching verified boot and installation |
| Linux | Only matching verified kernel boot UUID and application scope |
| iOS/macOS and Windows | Unavailable without a separately qualified epoch provider |
| Web | Never across page/browser restart |

The owner waived `physical_lifecycle` for the published 3.0.0 archive. Physical sleep/resume qualification remains pending. Simulator,
emulator, and VM evidence applies to the scenarios each environment exercises.
See the [3.0.0 owner approval](evidence/3.0.0-revised-owner-archive-approval.json) and
[virtual native results](evidence/3.0.0-virtual-native-and-provenance.json).
