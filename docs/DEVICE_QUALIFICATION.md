# Native and browser qualification

The owner historically deferred physical hardware testing for `0.1.0-dev.1` and approved a candidate-specific `physical_lifecycle` publication waiver for 3.0.0. [3.0.0 owner approval](evidence/3.0.0-revised-owner-archive-approval.json)

Record simulator, emulator, and VM results with the OS and build versions, commands, observations, source digest, and logs. Identify the test environment in each result.

## Native persistence harness

Issue #89 remains open for Linux changed-boot evidence, native keyring denial/recovery and evidence review against the frozen candidate. The historical API 35 same-boot/reboot runs from PR #80 and Linux same-boot/unavailable-keyring evidence remain historical results.

On 26 December 2026, a physical Galaxy A16 5G (Android 17 / API 37) passed an app-only local backup/restore into a fresh installation and rejected the unreadable old anchor offline. A separate namespace passed actual reversible storage access denial and subsequent offline recovery, with all four original file byte hashes unchanged. See the [physical Android persistence evidence](evidence/3.1.2-android-physical-persistence-2026-12-26.json). The tested build used v3.1.2 source with disposable example configuration and locally resolved lockfiles; it is supplementary device evidence, not qualification of an exact frozen release candidate. Representative Linux and other unexecuted device coverage remains distinct. No release gate is promoted.

From `example/`, choose a fresh run ID (8–64 ASCII letters, digits, underscores, or hyphens). Use the same ID, installed application, and device for successive phases:

```sh
flutter test integration_test/restart_test.dart -d <device-id> --dart-define=TRUE_TIME_RESTART_RUN_ID=<run-id> --dart-define=TRUE_TIME_RESTART_PHASE=seed
flutter test integration_test/restart_test.dart -d <device-id> --dart-define=TRUE_TIME_RESTART_RUN_ID=<run-id> --dart-define=TRUE_TIME_RESTART_PHASE=same-boot
# Android/Linux only. Reboot without uninstalling, then wait until uptime exceeds seed uptime.
flutter test integration_test/restart_test.dart -d <device-id> --dart-define=TRUE_TIME_RESTART_RUN_ID=<run-id> --dart-define=TRUE_TIME_RESTART_PHASE=changed-boot
```

Seed verifies the namespace was empty and checks the persisted record against the current boot proof and monotonic sample bounds. Android and Linux require the record to remain readable through restart. The reboot phase verifies the installation is unchanged, the epoch changed, and current uptime exceeds the saved anchor's uptime. On iOS, macOS and Windows, the offline restart must remain unavailable even with a readable record. Run the Web restart in the browser procedure below. If the runner clears application data, use an installation-preserving driver. Record durations and match results without logging raw epoch or installation identifiers.

The [Android reboot workflow](../.github/workflows/android-reboot-qualification.yml) runs the three phases on each of two fresh API 35 emulators. For an Android run with `flutter drive`, pass `--keep-app-running` and force-stop the process between phases with `adb -s <device-id> shell am force-stop dev.pschkllr.flutter_true_time_example`. Default `flutter drive` cleanup can uninstall the app and delete the seed. After reboot, wait for Android boot completion and user unlock before checking uptime and launching the final phase.

For backup testing, seed, create an OS-supported backup, restore into a fresh Android installation, and run `backup-restore` with the same run ID. If the platform rejects or omits the encrypted value, record evidence that the backup and restore ran and pass `--dart-define=TRUE_TIME_BACKUP_UNREADABLE=true`. If the value is readable, the harness requires the saved installation scope to differ from the current scope. The no-backup installation marker must stay local to the original installation.

For unavailable storage/keyrings, seed while storage works, stop the app, deny access or stop the test keyring in a disposable environment, and run `unavailable-storage` with the same run ID. The harness requires an actual storage error or timeout, a diagnostic event, and no restored anchor. Restore access afterward and repeat `same-boot` to confirm the original record is still present.

## Virtual lifecycle checks

Run `example/integration_test/lifecycle_test.dart` on a dedicated Android emulator or iOS simulator. It seeds an in-memory anchor from offline fixtures and disables the fixtures before the transition, so the first reading after resume must continue from that anchor. Keep the guest's wall clock stable during the run. The test uses guest wall-clock samples solely to bracket elapsed time across the two UTC reads. It requires the full reference interval to fit within the projected UTC advance plus or minus the sum of the two reported uncertainties. It also requires at least five seconds between Flutter's `paused` and `resumed` events in the same running test. If the test reporter buffers device output, start `flutter logs -d <device-id>` in another terminal before launching the test and watch that stream for the ready marker.

From `example/`, start the Android scenario in a terminal and save the log:

```sh
flutter test integration_test/lifecycle_test.dart -d <emulator-id> \
  --dart-define=TRUE_TIME_LIFECYCLE_SCENARIO=android-sleep-idle
```

Once the log shows `NATIVE_LIFECYCLE_READY`, run the following commands from another terminal. Start with the emulator unlocked and wait at least ten seconds in deep idle before waking it. Save the `dumpsys` output and verify it reports a non-awake display state and `IDLE` for deep idle. Run `unforce` and wake the emulator even if the test fails. Dismiss the emulator lock screen if necessary, keeping the example app installed and running.

```sh
adb -s <emulator-id> shell input keyevent KEYCODE_SLEEP
adb -s <emulator-id> shell dumpsys deviceidle force-idle
adb -s <emulator-id> shell dumpsys power
adb -s <emulator-id> shell dumpsys deviceidle get deep
sleep 10
adb -s <emulator-id> shell dumpsys deviceidle get deep
adb -s <emulator-id> shell dumpsys deviceidle unforce
adb -s <emulator-id> shell input keyevent KEYCODE_WAKEUP
```

From `example/`, start the iOS scenario on a booted simulator in a terminal and save the log:

```sh
flutter test integration_test/lifecycle_test.dart -d <simulator-udid> \
  --dart-define=TRUE_TIME_LIFECYCLE_SCENARIO=ios-background
```

Once the log shows `NATIVE_LIFECYCLE_READY`, switch to Settings for ten seconds, then return to the same app process. Verify the foreground app actually changes in Simulator. Leave the test running and keep the app installed.

```sh
xcrun simctl launch <simulator-udid> com.apple.Preferences
sleep 10
xcrun simctl launch <simulator-udid> dev.pschkllr.flutterTrueTimeExample
```

Record each run with the environment type and device/runtime build, OS and Flutter versions, exact commands, source digest, observations, and test and launcher logs. Include the transition, both UTC readings and their uncertainties, the pause-to-resume duration, UTC advance, and reference bounds from `NATIVE_LIFECYCLE_REPORT`. The Android scenario exercises display sleep and forced device idle in the emulator. The iOS scenario exercises app background and foreground in the simulator. Full frozen-candidate physical lifecycle qualification remains pending; the supplementary physical iPhone run below is separate.

## Supplementary physical iPhone evidence — 29 December 2026

Issue #147 records a physical iPhone 11 (iOS 26.6, build 23G71, arm64e) run against trunk commit `1e3994a585e2f2be43440b70702bd1fc854d29eb` (3.1.3), using Flutter 3.47.9, Dart 3.13.7 and Xcode 26.6. The [sanitized report](evidence/3.1.3-ios-physical-2026-12-29.json) retains the actual observations, raw benchmark reports, harness/fixture/lockfile hashes and executable identities. The [archived test-only harness](evidence/ios-physical-qualification-harness.dart.txt) adapts the existing deterministic lifecycle and restart fixtures and reuses the native read fixture. Package runtime source and lockfiles were unchanged; the disposable example host had development signing and generated platform configuration changes.

| Scenario | Observation |
| --- | --- |
| Native clock | `darwin.mach_continuous.us.v1`, 1 µs resolution; sleep-inclusive, stable session and nondecreasing elapsed time. |
| Background / foreground | Automated app switch to Settings and back; paused 14.696768 s. Projected UTC advance 55.641208 s; independently sampled wall-clock interval 55.641065–55.641098 s, within 25.574 ms combined uncertainty. |
| Screen lock / unlock | Owner-assisted screen lock; paused 24.349104 s. Projected UTC advance 46.746292 s; reference interval 46.746049–46.746228 s, within 36.417 ms combined uncertainty. |
| Native persistence | Fresh private Keychain namespace initially empty; fixture synchronization persisted a readable record with bounded monotonic sampling and no verified iOS boot proof. |
| Process restart | Three profile and three release fresh processes (six distinct PIDs). Seed remained readable, fixture sources rejected sync, estimate remained null and strict UTC threw. No offline anchor restoration was claimed. |

The lifecycle and restart sources are deterministic synthetic UTC fixtures; this is not live network qualification. Screen lock was owner-observed and the pause/resume transition measured in the same app process, not independently instrumented deep sleep. The default iOS failure-closed restart contract is unchanged. No OS reboot, system time changes, or personal app data access was required.

To reproduce the supplementary procedure in an isolated checkout of the tested revision, copy the archived harness into `example/lib/ios_qualification.dart`, choose a fresh run ID and a disposable app identifier with valid development signing, then:

```sh
cd example
flutter pub get --enforce-lockfile
flutter build ios --profile -t lib/ios_qualification.dart
# Install and launch the development-signed app on the physical device.
# At READY background, leave it for at least 10 seconds and return to the same process.
# At READY lock-sleep, lock for at least 10 seconds, unlock and return.
# At READY for process restart, copy the generated JSON before relaunch.
# Use an installation-preserving relaunch via Xcode/devicectl; repeat three times.
flutter build ios --release -t lib/ios_qualification.dart
# Update the same disposable installation, preserving its seed and marker.
# Relaunch three fresh processes; copy each completed report before the next launch.
```

The harness writes complete JSON atomically to its private temporary directory. Use Xcode/device tools to copy only this test app's report. For a different revision update the harness source label; for a new run change its namespace/run ID. The archived source is evidence, not a supported production example. See [read timings](NATIVE_READ_PERFORMANCE.md#supplementary-physical-iphone-latency) for the separate profile and release latency lanes. The run is supplemental, not qualification of the exact frozen publication candidate; no release gate is promoted.

## Read performance

Issue #10 adds a shared offline fixture, a standalone release app with JSON export, a profile integration driver, and separate host GC telemetry. Follow the [native measurement procedure](NATIVE_READ_PERFORMANCE.md) for paired before/after runs. Current-version physical iPhone release/profile latency is recorded in the supplementary report above; representative Android measurements, paired mobile comparisons, allocation/GC and native-resource observations remain pending.

Measure synchronous `now()` and `read()` on representative release builds. Record the hardware, OS, SDK, clock adapter, build mode, warmup, iteration count, latency distribution and allocations per read. Use an allocation profiler appropriate to the target and distinguish sampled results from exact counts. `tool/benchmark.dart` provides a Windows/Linux/macOS AOT latency smoke measurement when compiled with `dart compile exe`. Record representative mobile and browser results separately. Attach the methodology and raw results to the `read_performance` gate.

## Browser

Use two independently operated HTTPS endpoints and distinct provider labels with the example dart-defines. Verify HEAD, TLS, no-store, an exposed Date header and Age: 0, rejection when CORS hides Age, CORS failure, redirects, cancellation, and offline behavior. Run both JavaScript and WebAssembly builds in Chrome and record the browser version. Reload offline and verify the previous anchor is unavailable.

## Apple archives

Run the trusted Xcode 27.2 workflow on Apple silicon. Inspect iOS simulator/unsigned-release and macOS outputs, dependency privacy manifests, and actual required-reason API use. Record justified declarations and archive contents; do not invent a privacy reason. Inspect UIScene lifecycle behavior on a physical iOS device.
