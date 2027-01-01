# flutter_true_time

[![pub.dev version](https://img.shields.io/pub/v/flutter_true_time)](https://pub.dev/packages/flutter_true_time)
[![GitHub release](https://img.shields.io/github/v/release/PSCHKLLR/flutter_true_time)](https://github.com/PSCHKLLR/flutter_true_time/releases/latest)

Network-derived UTC timestamps for Flutter, anchored to a monotonic clock with explicit freshness and uncertainty. See [pub.dev](https://pub.dev/packages/flutter_true_time) for published versions.

This is an independently maintained rebuild of the trusted_time design/API baseline. It is not a drop-in replacement or an official upstream release. Historical license and NOTICE attribution is preserved in THIRD_PARTY_NOTICES.md.

## Use in a Flutter app

Install the latest published version from pub.dev.

```sh
flutter pub add flutter_true_time
```

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_true_time/flutter_true_time.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await TrueTime.initialize(
    persistence: PersistenceConfig(namespace: 'com.example.my_app'),
  );
  // Initialization starts a sync; it does not imply readiness.
  try {
    await TrueTime.waitUntilReady();
    final reading = TrueTime.read();
    debugPrint(reading.utc.toIso8601String());
    debugPrint('Estimated uncertainty: ' + reading.uncertainty.toString());
  } on TrueTimeException catch (error) {
    debugPrint(error.code); // Retry/show unavailable; never substitute system time.
  }
}
```

Omit persistence for an in-memory clock. Use an application-specific namespace and one writer per namespace/isolate; share an AnchorStore object when multiple engines intentionally share state. The Android bridge declares INTERNET permission through its library manifest. Sandboxed macOS applications need the network client entitlement.

Foreground startup attempts restoration and fresh synchronization concurrently. Fresh readiness does not wait for epoch/storage I/O, and valid restored state can also satisfy readiness early. Initialization completes after its bounded restoration attempt and does not imply readiness; use `waitUntilReady()` for the independent readiness wait.

Native defaults query time.cloudflare.com and ntp.netnod.se (distinct configured provider labels). Network/server policies may prevent consensus. These servers are external services, and the labels do not cryptographically prove operational independence. See [Cloudflare](https://developers.cloudflare.com/time-services/ntp/usage/) and [Netnod](https://www.netnod.se/ntp/connect-to-ntp-servers).

Use lowercase DNS hostnames for new `NtpSource` configurations. Keep the exact spelling for existing sources across launches and background jobs. Changing `Time.Example` to `time.example` changes the source ID. Repeating `TrueTime.initialize()` with that change throws `configurationConflict`. To switch, call `await TrueTime.dispose()` first. If a saved anchor used the old ID, plan for a fresh sync before offline restoration can work again.

## Upgrading to 3.0.0

- HTTPS source IDs are opaque. Update code that compares or displays the old URL-based IDs.
- Previously saved HTTPS anchors need one fresh sync after upgrading before offline restoration can resume.
- For cross-origin Web requests, configure each HTTPS endpoint to send `Age: 0` and expose `Age` through CORS. See [Browser setup](#browser-setup).

If upgrading from 1.x, see the [TrueTime API migration](docs/MIGRATION.md#version-200-truetime-api-rename).

## Read contract

| API | Result |
| --- | --- |
| now(), nowUnixMs(), nowIso() | Strict UTC; throws when unavailable or stale |
| read() | UTC, uncertainty, anchor age, source/provider evidence, and restored origin; throws when unavailable |
| estimate() | Labeled ready/stale reading, or null without a continuous anchor |
| waitUntilReady() | Bounded wait returning the same reading sampled as ready, including restored anchors |
| forceResync() | One shared bounded cycle; a replacement is queued after invalidation |
| loadAdvisoryHint() | Nullable, non-authoritative saved metadata; never supplies trusted time |
| status / events | Availability, sync state, failures, restoration, and clock diagnostics |
| dispose() | Releases timers/observation and cancels owned transport work |

UTC may move backward after a correction. Use a monotonic timer for durations; these timestamps do not provide unique IDs or globally ordered events.

Foreground `availabilityChanged` events include scheduled age/drift expiry, even without reads or automatic refresh. Background delivery can be delayed; resume resamples availability. Clock sampling failures and error-bound changes require a subsequent snapshot to discover. See the [expiry contract](docs/SPECIFICATION.md#foreground-availability-expiry).

Defaults remain: 30-minute foreground refresh, 3-second source timeout, 5-second cycle deadline, two sources from two named providers, 24-hour anchor-age limit, 5-second uncertainty limit, and 100-ppm drift budget. Uncertainty grows by 360 ms per offline hour at that budget, in addition to sampling and source error. This is an engineering estimate under stated assumptions, not an accuracy or security guarantee.

`TrueTimeConfig.maximumUncertainty` is the portable arithmetic limit (9007199254740991 microseconds). Values or projected bounds beyond it fail explicitly with `uncertain`. Representable bounds above your configured policy remain stale estimates.

A `schedulingFailed` event reports a maintenance failure. Its detail identifies the affected task. If an automatic diagnostic poll cannot sample the monotonic clock, initialization and resume sync continue. The next poll runs at the normal interval and establishes a fresh baseline. If task registration fails, a later sync retries refresh registration and resume retries diagnostic registration. See [lifecycle and diagnostics](docs/SPECIFICATION.md#lifecycle-and-diagnostics).

Each source gets its own `sourceTimeout` once a concurrency slot is available. This includes synchronous work in `TimeSource.query`. A sample received at or after the cutoff cannot vote, even if microtasks delay the timer. Other sources can still form a quorum.

Up to 1,024 sources (`TrueTimeEngine.maximumSources`) are supported; larger lists fail at construction. The sync deadline stops collection, including immediate-source chains. Previously accepted evidence may finish bounded consensus and queue persistence afterward; synchronous custom callbacks cannot be preempted. See the [deadline contract](docs/SPECIFICATION.md#state-and-synchronization) and [scaling measurements](docs/CONSENSUS_PERFORMANCE.md).

## Keep time fresh

Automatic refresh runs in the foreground, normally 30 minutes after a successful sync. On resume the Flutter facade resamples availability and starts or joins a fresh synchronization cycle. Recheck time when the app resumes or before a time-sensitive action. Use `forceResync()` for an explicit retry, such as a user tapping Synchronize or connectivity returning while the app is open. Calls coalesce within an engine. Inspect the outcome and sample again before proceeding.

If a refresh would replace a ready reading with a stale one, `sync()` or `forceResync()` returns a failed outcome with error code `staleRefresh`. The engine keeps the ready anchor and its saved record. Automatic refresh retries with backoff. Without a ready anchor, a successful sync can still provide a labeled stale estimate.

- **Ready** means the sampled reading meets your age and uncertainty limits. Take a new reading at the point of use.
- **Stale** means `estimate()` can still project UTC but the anchor exceeds one of those limits. The defaults are 24 hours of age and 5 seconds of uncertainty. Label the estimate and show its uncertainty if your app can display it. Use `now()` for actions that require a ready reading.
- **Unavailable** means there is no usable continuous anchor. Show unavailable when `estimate()` returns null or sampling fails. Avoid substituting the device wall clock.

A live anchor can become stale during a long suspension. On a cold start, an expired saved anchor is rejected, so the app waits for a successful network sync to show UTC.

Use `status` for current availability, synchronization activity, and the last sync error. Listen to `events` to refresh your display on changes such as `availabilityChanged`, `synchronized`, or `syncFailed`. Take a fresh snapshot on resume because event delivery can be delayed while the app is backgrounded. See the [example app](example/README.md).

Apps can request background execution through their own scheduler, such as Android WorkManager through [Workmanager](https://pub.dev/packages/workmanager) or iOS [BGTaskScheduler](https://developer.apple.com/documentation/backgroundtasks/bgtaskscheduler). Execution times and network access depend on the OS. In the scheduled callback, initialize plugins for the headless Flutter engine and use a `TrueTimeEngine` with `foreground: false` and `autoRefresh: false`. Headless sync requires a clock that includes sleep. Pass the same source configuration and trust policy as the foreground app, initialize the engine, and explicitly await `forceResync()`. Handle the outcome and dispose the engine before finishing the OS task.

To share a saved anchor, configure the same `AnchorStore` namespace and boot-epoch provider in both engines. In a headless engine you can use `SecureAnchorStore.open(persistence)` and `createPlatformEpochProvider(persistence)`. Enforce one writer per namespace across engines, isolates, and processes. The package serializes writes only for the same backend object within one isolate. Coordinate ownership until actual storage operations settle, including writes that outlive the sync deadline. Sync success describes the live clock. Track store completion separately for durability. If you cannot coordinate writers, use separate namespaces. The foreground engine attempts restoration during initialization. With the default providers, restored anchors require proven continuity on Android or Linux, and a fresh engine on iOS needs its own network sync. See the [persistence policy](#persistence-capability).

## Persistence capability

This table describes the implemented clocks and default restart policy. Physical sleep/resume and restart behavior remain unqualified. The 3.0.0 waiver covers the physical lifecycle gate for publication. [3.0.0 owner approval](docs/evidence/3.0.0-revised-owner-archive-approval.json) · [Compatibility matrix](docs/COMPATIBILITY.md)

| Platform | Clock | Offline restore after app restart |
| --- | --- | --- |
| Android API 24+ | CLOCK_BOOTTIME | Only with matching boot count, no-backup installation marker, clock domain, and trust policy |
| Linux | CLOCK_BOOTTIME | Requires a matching visible boot UUID and application namespace. See [VM and container limits](#linux-vms-and-containers). |
| iOS/macOS | mach_continuous_time | Fresh online sync required by the default provider |
| Windows | QueryPerformanceCounter | Fresh online sync required by the default provider |
| Web | Session-only portable clock | Fresh online sync after page/browser restart |

`loadAdvisoryHint()` on `TrueTime` or `TrueTimeEngine` can read compatible saved metadata while no live anchor exists. Its `AdvisoryTimeHint.conditionalLowerEdgeUtc` is recorded UTC minus recorded uncertainty, conditional on the original evidence. It is never advanced using uptime or wall time. The hint includes recorded UTC/uncertainty, source/provider IDs, and clock domain; its authentication, continuity, and replay-protection flags are false. It may help show that a device-clock value predates saved evidence, but cannot prove rollback, establish current UTC, authorize an action, or satisfy readiness. A faulty source or underestimated uncertainty can make the edge too late; replay can make it too old. Prefer fresh sync whenever available.

| Saved hint platform | Availability |
| --- | --- |
| iOS/macOS/Windows | A readable, compatible record may provide a hint without boot proof; trusted offline restore stays unavailable by default. |
| Android/Linux | Same advisory checks, independent of saved/current boot identity; trusted restoration still requires proven continuity. |
| Web | Only if the configured store retains a readable record with the same clock domain and policy; it never restores a session anchor. |
| Custom stores | The application must enforce namespace isolation and complete-record reads. Copied or replayed records are not detected by the hint. |

Schema, clock domain, policy, source/provider evidence, and recorded uncertainty are checked. Empty/inaccessible/incompatible storage yields null. The bounded read is independent of epoch lookup; a live anchor, fresh sync, disposal, or continuity loss supersedes it. It never changes readiness, trusted-time reads, or save sequence. Different namespaces use separate store slots. See the [advisory contract](docs/SPECIFICATION.md#advisory-saved-time-hint).

A reboot never authorizes reuse by comparing uptime alone. Missing epoch evidence, changed policy, expired/corrupt records, inaccessible storage, and restored backup mismatches fail closed. Apple removed app access to the iOS boot-session UUID; secure storage does not supply that proof.

Subscribe to `events` for legacy persistence diagnostics and to `restoreRejections` for opt-in typed rejection reasons:

| Event | Meaning |
| --- | --- |
| `restored` | A saved anchor passed all restore checks. |
| `storageFailed` | Retained for exceptional restore and save failures. |
| `persistenceUnavailable` | Boot evidence lookup is unavailable; fresh sync can still succeed. |

`TrueTime.restoreRejections` and `engine.restoreRejections` emit `RestoreRejectionReason` values. Reasons distinguish missing epoch, epoch/installation mismatch, clock-domain mismatch, changed policy, source/provider evidence mismatch, monotonic discontinuity, expiry, excessive uncertainty, corrupt data, unavailable storage, unsupported schema, deadline expiry, and unexpected validation failures. Empty storage and attempts superseded by fresh synchronization, continuity loss, or disposal emit no rejection. See [reason precedence](docs/SPECIFICATION.md#restore-diagnostics). Diagnostics contain no stored identifiers or upstream error text. The original `TimeEventKind` values and `TimeEvent` interface remain unchanged.

The engine persistence APIs and secure-store recovery are named extensions. Selective imports must include `TrueTimeEnginePersistence` or `SecureAnchorStoreRecovery` as appropriate. See the [3.1 upgrade notes](docs/MIGRATION.md#version-310) for existing implementations and application-owned members.

Storage keeps one active write and at most one pending complete record per shared backend. The newest pending record replaces older pending work; replaced saves fail with `storageSuperseded` and engines report `storageFailed`, while the in-memory clock remains usable. Caller timeout or disposal does not release the active writer; it proceeds to the newest pending record only after the backend settles. See the [persistence contract](docs/SPECIFICATION.md#persistence-and-restart-policy) for completion, shared-policy, and load ordering semantics. Opaque third-party sources that ignore cancellation retain their concurrency permit until their real Future settles.

For several engines sharing one backend object in one isolate, opt into `MonotonicAnchorStore.wrap(backend)` and pass that shared guard as `store` to every engine. It reads before each actual save while holding the writer slot and rejects a smaller monotonic point only when boot/installation, clock domain, and policy match. Rejection throws `storageStaleWrite`; engines emit a sanitized `storageFailed` detail with that code and retain live time. Equal points replace the whole record. Different or missing epochs and different policies remain incomparable and require exclusive namespace ownership. Read/decode failures preserve storage. This adds one storage read per actual save and provides no cross-isolate/process protection. Do not access the raw backend concurrently; use separate namespaces when ownership cannot be coordinated.

For explicit recovery, obtain the cached `SecureAnchorStore.open(persistence)` and call `recoverCorruptRecord()`. It reports an `AnchorRecoveryOutcome` and attempts deletion only for identifiable corrupt version-2 fields. It preserves unsupported schemas, unrecognized/malformed JSON, valid records, and ambiguous native failures. There is at most one deletion attempt per cached namespace/store in an isolate, including a failed deletion. Reads, writes, and recovery share backend ownership through actual completion, so a fresh queued write survives recovery and caller timeouts do not release the slot. Never access that namespace through another backend/isolate/process concurrently. Android broad reset-on-error and automatic algorithm migration are disabled; migration failures require host-managed investigation rather than a namespace reset. See the [platform audit and recovery outcomes](docs/SECURE_STORE_RECOVERY.md). Fresh network time remains usable even when persistence cannot recover.

### Linux VMs and containers

`CLOCK_BOOTTIME` includes ordinary Linux suspend on bare metal and suspend
observed by a Linux guest. A hypervisor pause or live migration can affect
elapsed time differently depending on the host and guest clocks. After a VM
snapshot restore or container checkpoint/restore, even a matching boot UUID
cannot prove that the clock counted the full interval. These operations are
unqualified. The drift budget cannot cover arbitrary clock jumps or stalls.

If continuity is uncertain, stop using the old time. On a `TrueTimeEngine`,
call `invalidateContinuity()` before `forceResync()`. With the
Flutter facade, await `TrueTime.dispose()` and initialize without the old
store or with a fresh namespace. Wait for a successful network sync before
using UTC again. Keep time unavailable while offline. See the
[Linux recovery guidance](docs/SPECIFICATION.md#linux-virtualization-and-clock-continuity).

## Browser setup

Supply at least two independently operated HttpsDateSource endpoints. Each must support HEAD, normal TLS verification, a browser-visible `Date` header and `Cache-Control: no-store`. For cross-origin requests, the server must send and expose `Age: 0` through CORS. Native and same-origin responses may omit `Age`. Redirects, cached replies, and missing evidence are excluded.

The demo accepts TRUE_TIME_HTTPS_A, TRUE_TIME_HTTPS_B, TRUE_TIME_PROVIDER_A, and TRUE_TIME_PROVIDER_B dart-defines. Missing browser configuration reports sourcesRequired instead of inventing trusted time.

## Development and compatibility

The minimum declared SDK is Flutter 3.41.0 / Dart 3.11.0. The qualification lanes pin Flutter 3.41.0 and 3.47.9. See the [compatibility matrix](https://github.com/PSCHKLLR/flutter_true_time/blob/main/docs/COMPATIBILITY.md) and [validation record](https://github.com/PSCHKLLR/flutter_true_time/blob/main/docs/VALIDATION.md) for platform evidence.

Use the version in `pubspec.yaml` to identify the Flutter package. The Android library leaves its Gradle project version unset. The example app gets its version name and code from Flutter.

The repository and example lockfiles use Flutter 3.47.9 / Dart 3.13.7. On that SDK, verify both snapshots before ordinary dependency resolution. Other supported SDKs can resolve independently with `dart pub get --example` in a disposable checkout. Pub consumers resolve their own dependencies.

```sh
dart pub get --example --enforce-lockfile
git diff --exit-code -- pubspec.lock example/pubspec.lock
flutter analyze
flutter test test test_flutter --coverage
dart test test
cd example
flutter run -d windows
```

The retained-quorum test controls the cycle timer so it can check which votes survive a deadline. Separate tests exercise real elapsed-time limits.

The Flutter-independent engine is exported from core.dart. Inject MonotonicClock, TimeSource, BootEpochProvider, AnchorStore, TimeScheduler, and WallClockReader for deterministic tests. Custom sources must expose an immutable configurationKey and honor CancellationSignal to release resources promptly.

No NTS authentication, TLS bypass, system-clock modification, untrusted wall-clock fallback, or OS-managed background worker is included. See the [threat model](SECURITY.md#threat-model) and the [specification, migration guidance, and release procedures](https://github.com/PSCHKLLR/flutter_true_time/tree/main/docs).

For each [issue](docs/ISSUE_WORKFLOW.md), create a branch from updated `trunk` and merge the reviewed PR back into `trunk`.

Reserve `main` for releases. Create a release branch from updated `main`, then merge `trunk` or cherry-pick selected commits from it. The release tool checks that the example locks the local package at the declared version. A bump with `--write` also updates that path entry in `example/pubspec.lock`. Preview the version bump with `dart run tool/release.dart patch` and follow the [release procedure](docs/PUBLISHING.md) to prepare and qualify the PR to `main`. Publish only from clean, updated `main` after the PR merges and publication is explicitly authorized.

`dart run tool/update_release_manifest.dart` records the tracked source digest. Before tagging or uploading, the CLI and tag workflow run the `dart run tool/release_check.dart --publication` preflight. Normal releases require recorded qualification and consumer and owner approval tied to the candidate bytes selected by Dart 3.13.7. The owner authorized a [recorded-qualification exception for 2.0.7](https://github.com/PSCHKLLR/flutter_true_time/blob/main/docs/PUBLISHING.md#owner-exception-for-207). Later exceptions require [candidate-bound owner approval](docs/PUBLISHING.md#candidate-bound-publication-exceptions). A bump invalidates evidence and cannot be combined with `--publish`. See the [device and browser procedures](https://github.com/PSCHKLLR/flutter_true_time/blob/main/docs/DEVICE_QUALIFICATION.md).
