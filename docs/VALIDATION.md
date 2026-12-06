# Historical first-release validation

Pub.dev lists `0.1.0-dev.1` as published on 14 November 2026. The registry reports archive SHA-256 `524ffcb78f129eb48afb84de78761e88d0e7033661c899aa66162fd8e4265c54`. Local isolated consumers on Flutter 3.41.0 and 3.47.9 resolved that exact version from the registry and passed both example tests. See the publishing guide for the [current smoke-test selection policy](PUBLISHING.md#published-package-smoke-coverage). [Registry metadata](https://pub.dev/api/packages/flutter_true_time)

A fresh checkout after the physical lifecycle waiver reproduced the 171-input manifest byte for byte. The Dart 3.13.7 guarded Pub dry run selected 165 files with zero warnings. Its selected-file digest matches the bytes used by the clean-checkout Android and Web consumer preflights. Formal candidate validation still requires selection from the isolated checkout after removing its development guard. [Post-waiver Pub selection](evidence/first-release-waiver-pub-selection.json)

After the physical testing waiver, Flutter 3.41.0 and 3.47.9 both passed Windows formatting, analysis, 111 core and facade tests, and both example tests. Both lanes reproduced source digest `e023d652ff6c1b62d240b784ab2b8c38b173306c7d96df11f01dafef5440d1f2` after testing. The hosted compatibility results below predate the waiver commit.

The revised CI workflows resolve Dart dependencies without preparing native example hosts in core jobs. They compare the source fingerprint before and after analysis and tests. Apple build jobs capture both the input fingerprint and the prepared-host fingerprint. Android jobs install the NDK required by both pinned Flutter versions before invoking Gradle, with up to three install attempts.

GitHub Actions passed all 15 compatibility jobs on `2da5fb4`. The six SDK jobs passed formatting, analysis, core and facade tests, and the example suite. The four Windows and Linux release builds passed. All ten SDK and desktop evidence archives matched GitHub's SHA-256 and recorded the current source fingerprint and their pinned SDKs. The four corresponding release gates passed. The desktop CI artifacts contain build metadata and dependency locks. Final binary archive inspection remains open for native provenance. [Hosted run](https://github.com/PSCHKLLR/flutter_true_time/actions/runs/43236480244) · [Artifact review](evidence/first-release-current-hosted-compatibility.json)

On Windows, both pinned SDKs passed analysis, 110 core and facade tests, and two example tests with the revised workflow sequence before the hosted run. Both copies preserved the new source fingerprint. A mock `sdkmanager` verified the retry behavior. [Workflow validation](evidence/first-release-ci-workflow-validation.json)

On `3849c56`, all three local Android lanes rebuilt an APK and an AAB against the revised fingerprint. The toolchains and six artifact hashes were verified. Windows Dart AOT and optimized browser JS/WASM read latency were also measured. Chrome recorded sampled JS allocations. Representative mobile performance measurements remain open. [Android rebuilds](evidence/first-release-android-workflow-rebuilds.json) · [Read performance](evidence/first-release-read-performance.json)

The Web gate passed on `3849c56`. Chrome ran the JS and WASM release builds from both pinned Flutter SDKs with the live `httpbin.org` and `httpbingo.org` HTTPS fixtures. All four runs reached ready with two provider groups, rejected hidden Date, CORS, nonzero Age and redirect controls, and aborted a delayed Fetch. On reload with both time origins blocked, the encrypted anchor remained in browser storage and the clock reported unavailable. [Live Web evidence](evidence/first-release-web-live.json)

The Android provenance audit resolved 59 distinct Maven runtime modules across the three build lanes. Cached POMs declared licenses for 51 modules. The other eight were Flutter engine and embedding coordinates. All six APKs and AABs contained native binaries and readable Flutter notice bundles with the expected engine component headings. Hosted Dart packages in all ten local lockfiles matched the license catalog. The provenance gate remains partial pending human review and the remaining native artifacts. [Provenance evidence](evidence/first-release-android-provenance.json)

For both pinned SDKs, the Windows SDK audit hashed the release engine DLL and ICU data, matched the engine notices to the SDK revision, and enumerated the regular PE imports. Four example and consumer lockfiles also matched cached package hashes and collected licenses for desktop secure storage and the Apple Objective-C asset hook. The source declarations identify GTK and libsecret on Linux and the bundled Objective-C asset on Apple. Final desktop and Apple archive inspection and human redistribution review remain open. [Native provenance evidence](evidence/first-release-native-provenance.json)

All hosted Dart package versions in the 16 lockfiles from the verified SDK and desktop build archives matched the license catalog. The audit also verified the recorded license-file hashes. [Hosted license coverage](evidence/first-release-hosted-license-coverage.json)

On Windows x64, the Dart 3.13.7 AOT fixture recorded about 431 bytes of observed young-generation growth per `now()` or `read()` call across three two-million-call runs each. Rounding contributes up to about 22 bytes per call to that estimate. The interval excludes the first and last partial GC spans. In a separate Windows Flutter 3.47.9 AOT profile run, VM service counters identified managed allocations on both read paths. Some batches undercounted deliberately retained marker objects and returned negative deltas, so aggregate allocations per call remain unverified. [Performance evidence](evidence/first-release-read-performance.json)

The optimized Dart WASM fixture measured 678.1–678.4 bytes of aggregate V8 managed-heap growth per read in six standalone Node runs. Chrome's V8 heap sampler estimated 384.7–398.4 bytes per call for the same compiled fixture across three fresh browser profiles. Both methods used a no-read baseline and retained-object control. The two measurements use different V8 builds and accounting methods. Representative mobile measurements remain open. [Performance evidence](evidence/first-release-read-performance.json)

The prepublication guarded Pub preview succeeded with zero warnings and selected 165 files, including the top-level license and complete upstream and Flutter template notices. [Release gates](release_gates.json) · [Prepublication evidence](evidence/first-release-qualification.json)

Independent Flutter 3.41.0 and 3.47.9 consumers resolved the same 165 guarded Pub-selected files as their only copy of the package. Both passed two consumer smoke tests and built JavaScript and WebAssembly in release mode. Chrome rendered all four builds with the intended entrypoint and no uncaught exceptions. The guarded preflight covers external dependency resolution and Web startup. Formal candidate validation remains open. [Consumer evidence](evidence/first-release-guarded-consumer.json) · [Selected file hashes](evidence/first-release-guarded-consumer-files.sha256)

Independent Android consumers built a release APK and AAB on each pinned SDK with JDK 17 and the corresponding qualified Gradle settings. Both APK manifests reported API 24. All four artifacts had valid signatures and three app ABIs, and both release R8 maps included the Java bootstrap bridge. The builds used debug signing. Device installation, native behavior, and formal candidate validation remain open. [Android consumer evidence](evidence/first-release-guarded-android-consumer.json)

Two fresh Windows checkouts reproduced the 171-input technical manifest byte for byte with both Git autocrlf settings. Pinned Pub dry runs returned zero warnings and selected the same 165 paths in both clones. The selected bytes matched across the fresh checkouts. The earlier guarded consumer preflights used different line endings in 75 example files, which produced a different selected-file digest. Final consumer and owner evidence must use the selected bytes from the isolated candidate. [Clean checkout evidence](evidence/first-release-clean-checkout.json)

Both pinned SDKs reran the Web consumer preflight using the audited clean-checkout bytes. Each passed three smoke tests, including a two-source sync through the public core API using deterministic fixtures. Chrome rendered all four release builds, using the intended JavaScript or WebAssembly entrypoint without uncaught exceptions. The package remained guarded. [Clean-checkout Web consumer evidence](evidence/first-release-clean-guarded-consumer.json)

Both Android consumer lanes rebuilt their APK and AAB using the same exact guarded package bytes as the clean-checkout Web preflight. All four artifacts passed signature verification, each contained three app ABIs, and the API 24 minimum and Java bootstrap bridge were verified on both lanes. These debug-signed builds cover compilation and packaging. Device installation and formal candidate verification remain open. [Clean-checkout Android consumer evidence](evidence/first-release-clean-guarded-android-consumer.json)

Both pinned SDKs passed Windows formatting and analysis, 110 core and facade tests, two example tests, and eight mocked Chrome source tests. The local Windows release builds require a suitable Visual Studio C++ toolchain. All four Web release builds rendered in Chrome with their intended JS or WASM entrypoint and no uncaught runtime errors. [Browser startup evidence](evidence/first-release-browser-startup.json)

GitHub Actions passed all six SDK core jobs and all four Windows and Linux release build jobs on `22507ec`. The archive hashes matched GitHub's published digests. Nine artifacts recorded the release fingerprint. The Flutter 3.41.0 macOS artifact recorded two new Podfiles and four changed xcconfig files, so the minimum-SDK gate remains partial. [CI artifact review](evidence/first-release-ci-compatibility.json)

The overall compatibility run failed on the Android current lane. The Linux runner's `sdkmanager` rejected the downloaded NDK 28.2.13676358 ZIP during project configuration. This lane built both artifacts in the recorded Windows qualification. [Failed GitHub job](https://github.com/PSCHKLLR/flutter_true_time/actions/runs/43212797316/job/131164401671)

The baseline, current, and built-in Kotlin Android lanes each produced a release APK and AAB on JDK 17. The current evidence records each artifact hash and the Gradle, AGP, and Kotlin versions reported by the build.

The Windows Dart AOT smoke run measured `now()` and `read()` using the QPC adapter. Representative release-build timing and allocation evidence remains open. Public checks returned HTTP 404 for the package name and showed that private vulnerability reporting is disabled on the repository. Upstream and collected dependency notice hashes were verified. Human and native redistribution review remains open.

## Earlier qualification snapshot

12 November 2026, Windows x64. Source digest `bc95cb148d87d09a324da954e86e6cd99fae11efcbffc52d3714674a0ae1d8b4`.

| Check | Result |
| --- | --- |
| Flutter 3.41.0 / Dart 3.11.0 | Independent resolution; analysis clean; 106 tests and example widget test passed |
| Flutter 3.47.9 / Dart 3.13.7 | Independent resolution; analysis clean; 106 tests and example widget test passed |
| Android baseline | APK and AAB passed; AGP 8.11.1, Gradle 8.14, Kotlin 2.2.20, JDK 17.0.21+9 |
| Android current | APK and AAB passed; AGP 9.1.0, Gradle 9.3.1, Kotlin 2.4.0, JDK 17.0.21+9 |
| Android built-in Kotlin | APK and AAB passed; same current versions, built-in enabled, legacy Android Kotlin plugin absent |
| Web JS/WASM | Both release variants built on both pinned SDKs; all four rendered in Chrome 157.0.8103.40 with intended entrypoints and no uncaught page errors |
| Chrome source regression | 8 mocked HTTPS/cancellation tests passed per SDK; live HTTPS/CORS blocked because caller-operated endpoints were unavailable |
| Source portability | Fresh LF and Windows-autocrlf clones produced identical canonical digests; Linux checkout execution still pending |
| Windows release | Both exact SDK attempts blocked by missing suitable Visual Studio toolchain |
| Linux / Apple | Blocked: no Linux environment or Apple silicon Xcode 27.2 runner available here |
| Physical lifecycle, native storage, reboot/backup | Blocked: devices/keyrings unavailable; executable restart harness supplied |
| GitHub qualification workflows | Updated and syntax checked locally; enhanced revision not pushed or run remotely |

The five review corrections have regression coverage, including delayed restoration, quorum retention at deadline, NTP error cleanup, unknown provider labels, and source/evidence tampering. The Android configuration round-trip test also checks AGP settings classpath alignment and modern Kotlin compiler options. Android artifacts use the generated debug signing configuration for compilation checks only.

Exact commands, exit codes, resolved dependency locks, runtime Maven graphs, artifact hashes, and toolchains are in evidence/enhancement-minimum.json, evidence/enhancement-current.json, and evidence/enhancement-builtin.json. Browser and checkout records are in evidence/enhancement-browser-startup.json and evidence/enhancement-checkout-portability.json. Older evidence files are historical.

The three Android build gates passed on this earlier snapshot. Evidence for a different source digest is historical.
