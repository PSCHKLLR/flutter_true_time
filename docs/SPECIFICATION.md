# flutter_true_time specification — revision 0.3

This is the current implementation specification. It was first drafted on 12 November 2026 for the historical `0.1.0-dev.1` prerelease.

## Purpose and limits

Provide reliable UTC app timestamps independent of subsequent device wall-clock changes. Required behavior includes bounded multi-source synchronization, conservative uncertainty, offline projection, explicit availability, lifecycle handling, and safe optional persistence. This is not a tamper-proof authority, licensing mechanism, unique-ID generator, or globally ordered clock.

All DateTime reads are UTC. A strict read requires a continuous anchor whose age and estimated uncertainty satisfy the configured policy. Explicit estimates may expose stale anchors but never substitute DateTime.now(). Correcting a clock may move UTC backward.

## Anchor and uncertainty

An anchor consists of UTC, a paired monotonic instant, uncertainty, accepted sources/groups, and clock-domain/session evidence. Projection is anchorUtc + currentMonotonic - anchorMonotonic. Reads have no network/storage/asynchronous work; native sampling can perform synchronous FFI calls.

Include network precision, round-trip bounds, local sample/reference quantization, sampling overhead, and drift. The offline drift increment is elapsed microseconds multiplied by driftPpm / 1,000,000, rounded upward. Local clock capabilities expose domain, resolution, sleep continuity, and whether a boot-epoch provider can be used.

Uncertainty is supported from zero through 9007199254740991 microseconds (`TrueTimeConfig.maximumUncertainty`), inclusive. Engine construction rejects a higher configured maximum. Check contributions and sums before addition; reject nonfinite or unsupported drift before integer conversion. Read/estimate/now fail with `TrueTimeException` code `uncertain` if the computed bound exceeds this range, rather than wrapping, rounding away integer bits, or reporting ready. Representable uncertainty above the configured policy still yields a stale estimate. Consensus uses exact integer endpoints, spans, and midpoints on native and JavaScript targets. Record construction/decoding rejects unsupported uncertainty, and restore rejects a base uncertainty above the current policy before projection; rejected records do not advance write sequences.

A source whose combined projection uncertainty or drift exceeds the portable
range is excluded and reported by source ID in `SyncOutcome.failures`.
Only usable intervals can claim a resolved endpoint. An invalid common
reference fails the cycle. The remaining intervals must independently form
a valid quorum to replace the current anchor.

Group usable samples by case-insensitive effective endpoint. If their closed
intervals have no common point or their normalized provider groups differ,
exclude the entire endpoint. Otherwise use the unchanged interval of the
lexicographically smallest source ID. Report each excluded alias as
`duplicateEndpoint`. Completion order cannot add votes or narrow uncertainty.

Windows uses QPC/frequency with overflow-safe tick conversion; Android/Linux use CLOCK_BOOTTIME; Apple uses mach_continuous_time. Unknown native capabilities fall back conservatively to a session-only Stopwatch, with a documented portable uncertainty allowance. Claims about sleep/resume or restart behavior on physical devices require recorded qualification for the relevant scenario. A candidate-bound physical lifecycle waiver applies only to publication eligibility. [Publication waiver policy](PUBLISHING.md#candidate-bound-publication-exceptions)

Native sampling returns a new immutable snapshot and bounds local error by clock resolution plus the measured synchronous sampling duration. Internal scratch buffers and the overhead Stopwatch may be reused within one clock. Reentrant reads require separate scratch/watch state, and native pointer owners must not cross isolates. An engine does not free an injected clock when disposed; clock-owned native storage is finalized when unreachable. Buffer reuse must not change clock domains, continuity, tick conversion, or fallback behavior.

## State and synchronization

Availability is unavailable, ready, or stale, independently from synchronization activity. A failed refresh preserves a valid anchor. Informational wall-clock/timezone changes must not invalidate it. Epoch change, monotonic regression, and suspension of a noncontinuous clock invalidate continuity.

At publication, compare the candidate and the continuous current anchor at the same monotonic snapshot. Equality at the age and uncertainty limits is ready. If the candidate is stale and the current anchor is ready, synchronization fails with `staleRefresh`. Emit `syncFailed`, keep the existing expiry task and saved record, and use the usual automatic retry policy. Do not emit `synchronized` or advance the write sequence. With no ready anchor, a valid stale candidate can still be published and saved. Ready candidates may correct UTC backward.

waitUntilReady samples one candidate per check and completes normally only with that same candidate when its availability is ready. This applies to the already-ready fast path, events, and initialization completion. Stale or unavailable candidates continue waiting within the original timeout. Readiness describes the returned reading's sampled instant; callers must take another reading for later decisions because the anchor may expire after sampling.

If a readiness check fails while sampling the monotonic clock, waitUntilReady completes with that original error and stack trace, including checks triggered by events or initialization completion. The wait subscription is cancelled on success, failure, disposal, or timeout.

Each `TimeSource.id` must be stable, unique and contain at least one
non-whitespace character (`id.trim().isNotEmpty`). The engine compares IDs
exactly and preserves them in readings and saved anchors, including surrounding
whitespace. Construction throws `ArgumentError` for blank IDs or, when a store
is supplied, an empty clock domain, before any query or write.

When callers supply sources again, `TrueTime.initialize()` compares the list
length and each source's exact ID and configuration key in order. A mismatch
throws `configurationConflict` and leaves the active engine unchanged.
Omitting sources retains the existing list. Call `TrueTime.dispose()` before
reconfiguring.

`NtpSource.id` preserves the supplied hostname case in `ntp:<host>:<port>`.
The endpoint and configuration key still normalize hostname case. A case-only
edit therefore preserves the policy fingerprint, but a saved anchor that
selected the old ID fails the exact evidence check with `evidenceMismatch`.
A fresh sync can save evidence for the new spelling. Changes to the port or
normalized provider group change the fingerprint and yield `policyChanged`
when earlier restore checks pass.

Sources return intervals paired to a monotonic reference. A pairing must be
within the cycle's monotonic session and at or before the engine's receipt
snapshot. Pairings beyond receipt are reported as `invalidSample` even if
elapsed time catches up before consensus. Query in bounded concurrency, deduplicate configured and resolved endpoints, require named provider diversity, and select deterministic maximum-support interval consensus. Equally supported disjoint results fail. A provider label is an application assertion, not proof of independence.

Construction rejects source lists above `TrueTimeEngine.maximumSources` (1,024) with `ArgumentError`; no source is silently dropped. Consensus uses O(n log n) endpoint processing and O(n) retained state, with exact closed-interval boundary and provider-diversity semantics. Collection uses a separate monotonic Stopwatch budget, checked before transport invocation and after a query returns. Results observed at or after the budget expire are rejected even if the deadline Timer has not run. Each worker yields after 32 attempts so queued lifecycle/timer callbacks can run. Already accepted evidence may finalize and queue persistence after expiry; this bounded finalization and at most one synchronous injected callback/check step are deadline overhead. Synchronous application code and platform scheduling cannot be preempted, so the deadline is not a hard real-time return guarantee. No additional storage wait begins after the budget expires.

The per-query `sourceTimeout` begins immediately before `TimeSource.query`, after permit acquisition. Waiting for a permit counts only against the cycle deadline. Synchronous invocation and asynchronous completion share one budget. At or beyond the cutoff the engine cancels the query with `sourceTimeout`, records the failure and excludes the sample, even when microtasks delay the timer. An expired or cancelled cycle retains its own cancellation reason. Other timely sources can establish quorum.

One cycle runs per engine. Calls normally coalesce; invalidating an active cycle queues a replacement for a foreground resume. Cancellation propagates to built-in sockets/clients on deadline, disposal, or continuity loss. Permits belong to actual query futures, so noncooperative external implementations cannot inflate concurrency after timeout.

Cancellation wrappers observe supplied operation futures even if their signal is already cancelled. They retain synchronous cancellation in that case, without registering a listener or creating a deadline timer; opaque underlying work is not stopped by the wrapper alone.

NTP validates header, originate nonce, packet endpoint, server timestamp order, precision/dispersion, and eras within 2020–2100. HTTPS Date is a coarse fallback requiring valid TLS, a usable Date header, and Cache-Control: no-store. Cross-origin browser requests also require a visible Age: 0 header. Native and same-origin responses accept absent or zero Age. No response receives an authenticated/NTS label.

HTTPS readings, diagnostic keys, and new records identify sources by an
opaque digest of their normalized origin. Transport errors use fixed
messages. The separate policy fingerprint still incorporates the full
configured request URI through a digest. Existing records written with the old
HTTPS configuration identity require fresh synchronization.

Invalid NTP replies are discarded while waiting for valid evidence within the original query deadline. Clock continuity loss and transport failures end the query. Synchronous receive failures retain their original error and stack, and release the owned listener and socket. Queued callbacks cannot complete a response twice if cancellation has already settled it; failures do not escape into the callback zone or wait for the source deadline.

With persistence configured, `retryBootEpoch()` explicitly retries unavailable
boot evidence while preserving a usable live anchor. It returns whether
verified evidence is available in the same continuity generation. Concurrent
requests coalesce within the source timeout. A timed-out provider operation may
finish later without changing the cached result. A later successful sync can
include recovered evidence in a new record.

Defaults: refresh 30 minutes; source timeout 3 seconds; cycle deadline 5 seconds; minimum two sources/two known provider groups; maximum anchor age 24 hours; maximum uncertainty 5 seconds; drift budget 100 ppm. Retry uses capped exponential backoff and jitter.

The built-in scheduler and engine timeouts split delays above 20 days into
checkpoints of at most 20 days to fit browser timers. Each checkpoint uses
monotonic elapsed time to calculate the remaining delay. Cancellation releases
the active timer. Custom schedulers receive the configured maintenance delay
and must support its range. Availability expiry retains its one-day checkpoints.

## Lifecycle and diagnostics

Track foreground state separately from clock validity. Native continuous anchors can remain readable while backgrounded; automatic refresh and informational diagnostic polling stop. Portable clocks invalidate on suspension. Initialize from the current Flutter lifecycle state and resume with a fresh cycle if a previous one was invalidated.

An injected foreground wall-clock reader can detect jumps and timezone changes. It is used only for diagnostics, never as a trusted time source. The default diagnostic interval is 30 seconds and jump threshold 2 seconds plus sampling allowances.

If the optional wall-clock reader throws, skip the poll silently and clear the diagnostic baseline. If monotonic sampling fails during an automatic poll at initialization, on resume, or on a timer, clear both samples and emit `TimeEventKind.schedulingFailed` with the detail `Diagnostic poll sampling failed`. The event omits the underlying error. Explicit `pollDiagnostics()` calls and direct reads still propagate monotonic sampling errors.

In either automatic failure case, initialization and resume sync continue. A current foreground poll schedules one retry at the normal interval. The first successful poll establishes a fresh baseline without reporting wall-clock or timezone changes across the gap. A failed diagnostic sample leaves the anchor and last network error unchanged. A detected monotonic regression or session change still invalidates continuity.

If an injected scheduler throws while registering refresh/retry or diagnostic polling, emit `TimeEventKind.schedulingFailed` with the task purpose and retain the network sync outcome, last network error, and anchor. Complete all coalesced cycle callers normally; initialization and resume continue. No task is registered for that failed attempt and there is no immediate retry loop. A later manual sync retries refresh/retry registration; resume retries diagnostic registration. Applications can observe this event to detect loss of automatic work.

## Foreground availability expiry

If a scheduled task throws during cancellation, the engine releases its
ownership and ignores stale callbacks. While the engine is open, it emits
`schedulingFailed` with the task purpose. Disposal attempts each cancellation
and closes the event stream so pending readiness and sync calls can settle.

For a live or restored ready anchor, a separate task on the injected `TimeScheduler` publishes `availabilityChanged` when deterministic anchor-age or drift uncertainty exceeds policy, even with `autoRefresh: false` and no external reads. Equality remains ready: the scheduled crossing is the first invalid integer microsecond, using the same ceil-rounded drift and latest sampled clock-error bound as reads. Early callbacks rearm; delayed callbacks resample current monotonic time and emit only changed availability. Delays longer than one day use one-day checkpoints to stay within browser/native timer limits. Refresh and diagnostic tasks remain independent.

New anchors and changed sampled error bounds recompute expiry; repeated reads with the same anchor/error reuse one task. Continuity loss, suspension, and disposal cancel expiry and make old callbacks inert. Continuous anchors can remain readable while suspended, but background event delivery is not guaranteed; resume immediately resamples before starting fresh synchronization. Session-only suspension still invalidates continuity. OS timer suspension can delay delivery until the event loop resumes.

Changes in sampling error or clock continuity can only be discovered by a new snapshot. Expiry callbacks contain sampling failures and report `schedulingFailed`; a later read, sync, or resume can retry. Registration failures similarly preserve the accepted anchor and emit `schedulingFailed`. If drift arithmetic becomes unsupported at expiry, availability becomes stale while reads retain their existing explicit `uncertain` failure. No wall-clock timestamps or busy polling are used for UTC projection.

## Persistence and restart policy

Persistence is opt-in with an application-specific namespace. Use a single writer per namespace/isolate, or share the same AnchorStore object across engines. The secure backend stores a complete version-2 record. It contains UTC/monotonic anchor, uncertainty, source/provider evidence, clock domain, verified epoch/installation scope, trust-policy fingerprint, and write sequence.

The version-2 sequence is a local counter in 1..9007199254740991 (`AnchorRecord.maxSequence`), the portable exact integer range for native and JavaScript consumers. Record construction and decoding reject values outside this range. Adopt a saved sequence only after all restore checks accept the anchor; rejected records cannot change the counter. The first fresh save without an accepted restore uses 1. After an accepted restore, saves increment the counter and wrap from the maximum to 1; a later restart can restore that wrapped record normally. Sequence values are neither globally unique nor an anti-rollback mechanism. The serialized writer queue determines write order across rollover and between engines sharing a backend.

Initialization and synchronization share one bounded boot-epoch lookup per continuity generation, including its pending and unavailable outcomes. Continuity loss starts a separate lookup; results and diagnostics from earlier generations are ignored. Disposal releases waiting callers, and a cycle deadline can end that cycle's wait without releasing another caller's shared lookup.

Foreground initialization starts restoration and fresh synchronization concurrently. Queries and fresh readiness do not wait for epoch or storage I/O. A valid restore can satisfy readiness first; late restoration cannot replace fresh time or cross continuity generations. `initialize()` completes after the restoration attempt, not after network completion, and does not imply readiness. With `foreground: false`, initialization attempts restoration without automatic network work.

Restoration shares one `sourceTimeout` budget across epoch lookup and load: if epoch lookup consumes it, load is skipped; otherwise load receives the remaining budget. Fresh persistence joins epoch lookup only after publishing the live anchor, within the cycle's remaining deadline. A deadline during this join preserves accepted network evidence and may save without restart evidence; such a record cannot authorize restart restoration. A later cycle can persist newly available matching epoch evidence. `waitUntilReady()` keeps its independent caller timeout and can return before initialization or persistence finishes. Disposal releases waits and late failures remain observed; actual backend write ownership is unchanged.

Restore only after validating the schema, supported UTC range, evidence/source mapping, uniqueness, quorum, policy fingerprint, clock domain, verified epoch, nonregressing monotonic time, age, and uncertainty. A process-local random session identity is never a boot identity. Caller timeouts must not release the underlying serialized writer; old writes cannot overtake new writes.

`SerializingAnchorStore` retains at most one active complete-record snapshot and one pending snapshot per backend object/isolate. Save arguments are deep-snapshotted before queue selection. A newer save replaces a not-yet-started record and promptly fails that record's future with `TrueTimeException` code `storageSuperseded`; it does not wait for the active backend or imply that the superseded record was written. A successful save means the backend completed that specific snapshot. A failed backend write propagates its error/stack and releases ownership only after it settles, allowing the newest pending record to proceed. Late failures remain observed after caller timeout or disposal.

Engines sharing one backend share this single pending slot, including when their policy fingerprints or sequences differ: newest invocation wins, records are replaced whole, and no evidence is combined. Different backend objects/namespaces have independent queues. Restore still requires the caller's matching policy and continuity checks. A shared backend represents one record slot; separate processes or distinct backend objects must not write the same namespace concurrently.

`load()` waits for writes preceding the call (or the replacement of a preceding pending record) to settle before invoking the backend read. Superseding a pending save cannot prematurely release that read barrier. Errors do not prevent a subsequent load of the last saved record. Later saves may already be active when the read occurs, so an atomic backend read may return a later complete record. Loads do not pin superseded snapshots or stop coalescing. The writer bounds retained pending snapshots, not record byte size or work/futures retained by external callers or backend implementations.

`MonotonicAnchorStore.wrap(backend)` opts into comparison under the same serialized writer slot. All namespace access must use the shared guard in one isolate, with complete-record atomic backend writes. One extra read per actual save permits comparison with existing durable state, including the first save after process startup. It decodes incoming and stored records; read/decode failures prevent replacement. For matching non-null boot/installation epoch, clock domain, and policy fingerprint, a smaller `monoUs` throws `storageStaleWrite` without invoking the backend write. Equal points replace whole records; sequence rollover never participates in ordering. Different/missing epochs, domains, and policies cannot be ordered by uptime and are replaced according to invocation order under the existing exclusive-owner contract. The application must establish the current continuity before changing those values. Rejected writes produce a sanitized engine `storageFailed` detail identifying `storageStaleWrite` and never invalidate a live anchor. The active comparison/write retains ownership after timeout/disposal; pending coalescing and load barriers remain unchanged. A newer pending snapshot that never reached storage may still be superseded.

This guarantee is cooperative and scoped to one shared object/isolate. A read followed by write without that exclusive serialized slot has a race. Default native secure storage exposes neither transactional compare-and-set nor a portable cross-process lock; no cross-process guard is claimed. Android process locking and backend-native CAS remain possible future implementations requiring separate native validation. Use one owner or separate namespaces for foreground/headless processes. The opt-in design leaves default write latency and storage-error behavior unchanged.

Android uses public BOOT_COUNT and a persistent installation UUID stored in noBackupFilesDir. Linux uses the kernel boot UUID plus the application namespace. Their offline restoration is limited to the same proven boot/installation. Default Apple/Windows providers report unknown continuity and require fresh network time after restart. Web always requires fresh time after page/browser restart. A reboot, restored backup mismatch, unknown epoch, or inaccessible storage never fabricates trust.

See the [offline restore design note](OFFLINE_RESTORE_DESIGN.md) for the Apple and Windows boot-continuity candidates and the decision to retain fresh synchronization after an app restart.

Storage failures, timeouts, and superseded saves leave a valid in-memory anchor usable and emit `storageFailed` diagnostics. Restoring a usable anchor immediately completes readiness, without waiting for the network. Disposal cancels owned deadline timers while preserving ownership of already-running opaque backend writes and the newest queued snapshot.

Publishing a new network anchor with persistence enabled queues a version-2 record even when sample collection runs to its deadline. Sync waits for persistence only within the cycle budget. Storage observation remains bounded by the source timeout and can report a failure after sync returns. The writer keeps its position until the backend settles.

### Linux virtualization and clock continuity

Linux [`CLOCK_BOOTTIME`](https://man7.org/linux/man-pages/man2/clock_gettime.2.html)
includes time the kernel spends suspended, both on bare metal and during a
guest-managed suspend. The default Linux provider reads the boot UUID visible
at `/proc/sys/kernel/random/boot_id` and uses the application's persistence
namespace as the installation scope. A match checks boot and storage scope.
It cannot establish that the elapsed clock tracked real time throughout a
virtualization operation.

The following operations have no continuity qualification in this package.

- **VM pause and live migration.** The guest may need to catch up after a
  pause. The result depends on the hypervisor, clocksource and migration
  mechanism. [KVM's migration notes](https://docs.kernel.org/virt/kvm/x86/timekeeping.html#migration)
  describe possible timing effects. A migration alone does not imply a stall.
- **VM snapshot restore.** [A full VM snapshot](https://www.qemu.org/docs/master/system/images.html#vm-snapshots)
  can restore guest memory and disk together. The clock baseline, live anchor
  and saved evidence can agree with each other while omitting elapsed time.
- **Container checkpoint/restore.** [Linux time namespaces](https://man7.org/linux/man-pages/man7/time_namespaces.7.html)
  can offset `CLOCK_BOOTTIME`. The application namespace does not identify the
  kernel time namespace. Do not assume readings across restores are comparable.

A nonregressing clock can still miss an interval. Drift accounts for rate
error over measured elapsed time and cannot bound an arbitrary discontinuity.
The optional `wallClockChanged` diagnostic can also reflect a user adjustment,
and a restored baseline can hide a gap. Neither the event nor its absence
establishes continuity. Never advance or correct the anchor from wall time.

When the host cannot establish continuity, stop serving the old anchor. On a
live engine call `invalidateContinuity()` and await a successful
`forceResync()`. Invalidation leaves durable records intact. On restart or
after `TrueTime.dispose()`, omit persistence and any custom store or select
a fresh, isolated store namespace. Require a fresh network sync before using
UTC again. `waitUntilReady()` alone can accept a restored anchor if the old
store is reused. If sync fails, keep time unavailable.

## Advisory saved time hint

`TrueTimeEngine.loadAdvisoryHint()` and the Flutter facade delegate return `Future<AdvisoryTimeHint?>`. The hint is available only while the engine has no live anchor. Read the configured store within one source-timeout budget, without waiting for boot evidence. A failed/timed-out read, empty store, malformed/unsupported schema, invalid record, clock-domain mismatch, changed policy, source/provider count/membership/mapping mismatch, or recorded uncertainty above policy returns null. Custom stores own namespace isolation; the API never searches other stores or namespaces. Default secure-store keys remain namespace-specific. Compatible replayed/copied data within a namespace cannot be detected.

Return original UTC, uncertainty, source/provider lists, clock domain, and `conditionalLowerEdgeUtc = recordedUtc - recordedUncertainty`. The lists are immutable. Subtraction uses checked BigInt arithmetic before conversion to exact portable UTC microseconds. There is no elapsed-time or wall-clock projection, current anchor-age calculation, boot/installation continuity assertion, or authentication. The model explicitly reports `isAuthenticated`, `hasVerifiedContinuity`, and `isReplayProtected` as false. Old records may still provide an old advisory edge; wrong source clocks and underestimated uncertainty can put that edge after real UTC. This is an informational comparison with saved evidence, not a guaranteed current-time floor or rollback detector.

The operation never installs an anchor, advances the save sequence, emits restored/readiness events, or drives now/read/estimate/waitUntilReady. It samples the monotonic clock only to notice continuity loss, and drops pending results after disposal, a generation change, or publication of a fresh anchor. A call after disposal retains the normal lifecycle error; errors during the advisory read return null. No cached hint becomes authoritative after being returned. The trusted restore policy remains unchanged on every platform.

Concurrent calls and retries share at most one actual pending hint load per engine. Each caller has its own bounded wait. Timeout and continuity loss do not release that underlying read; ownership ends only when the backend future settles, with late errors observed. A later call can start a new read after actual completion.

## Scoped secure-store recovery

`SecureAnchorStore.recoverCorruptRecord()` is explicit and returns a sanitized `AnchorRecoveryOutcome`; normal loads do not delete records. A readable JSON object with positive integer version other than 2 is unsupported and preserved. Unparseable JSON, non-object values, and unidentifiable versions are preserved. Only a recognizable integer version 2 that fails AnchorRecord field/UTC/epoch validation permits deletion of the one anchor key. A structurally valid record rejected for policy, age, epoch, or evidence remains valid stored data and is never deleted by recovery.

The cached secure-store object serializes load, save, and read/classify/delete through actual backend completion. Writes snapshot their JSON before entering that queue. A fresh preceding write is validated instead of deleted; a later write waits for recovery and then replaces the old value. Caller timeout does not release ownership or cancel an opaque native operation. One delete attempt per cached store/isolate is allowed, including failures; non-deleting observations do not consume that allowance. No deleteAll or algorithm/namespace reset is invoked. All users must share this object in one isolate and maintain exclusive ownership against external/native writers. Recovery does not establish time trust or change engine readiness.

Android resetOnError and migrateOnAlgorithmChange are explicitly false. Generic native errors never prove permanent corruption; null may mean absence or unreadability. Restore stays fail-closed and fresh sync can still publish a live anchor if storage fails. See [outcomes and pinned platform-source audit](SECURE_STORE_RECOVERY.md) for native ambiguity and operational limits.

## Restore diagnostics

A current restoration attempt emits at most one `RestoreRejectionReason` on the opt-in `restoreRejections` stream. The facade exposes a static stream; engines expose it through `TrueTimeEnginePersistence`. The original `TimeEventKind` values, `TimeEvent` constructor, and implicit interfaces remain unchanged. No raw epoch, installation scope, stored content, or upstream exception is included. This diagnostic never grants readiness or advances the save sequence.

The existing single source-timeout budget covers epoch lookup and load. `deadlineExceeded` means that budget expired before load could start or while waiting for load; it makes no claim about whether an unread record exists. Read failures map to `storageUnavailable`, except `FormatException` from a store decoder maps to `corrupt`. Custom stores should use `FormatException` for malformed encoded data and other exceptions for storage access failures. The default secure store rejects non-object JSON with `FormatException`.

For a loaded non-null record, precedence is: a missing/non-positive/non-integer version is `corrupt`; another positive integer version is `schemaUnsupported`; invalid version-2 fields are `corrupt`. Successfully decoded records then use this order:

1. `noEpoch`: current or stored verified epoch is absent.
2. `clockDomainMismatch`: record and current clock domains differ.
3. `epochMismatch`: boot or installation scope differs.
4. `policyChanged`: trust-policy fingerprint differs.
5. `evidenceMismatch`: source/provider count, membership, or selected mapping differs.
6. `monotonicDiscontinuity`: current elapsed time precedes the saved point.
7. `expired`: anchor age exceeds policy.
8. `tooUncertain`: projected uncertainty exceeds policy or its supported arithmetic range.

Read, decode, unsupported-schema, and in-flight load timeout failures also emit the existing generic `storageFailed` diagnostic for compatibility. An exhausted budget before load stays silent on the legacy stream. Ordinary validation rejections do not emit `storageFailed`; projection arithmetic exceptions retain their legacy generic failure. Empty storage emits no rejection. Disposal, continuity-generation changes, and a fresh anchor supersede restoration and suppress its rejection and storage-failure diagnostics, including late errors. The separate boot-lookup `persistenceUnavailable` diagnostic retains its existing behavior.

Unexpected restore-validation exceptions are contained and report `validationFailed` plus the legacy sanitized `storageFailed`. An exception while sampling an already accepted restored anchor reports only the legacy failure; it does not retract acceptance or emit a rejection. Direct clock-read failures retain their existing behavior.

## API and platform qualification

Version 2.0.0 exposes TrueTime initialize/now/read/estimate/waitUntilReady/forceResync/status/events/dispose, TrueTimeEngine in core.dart, TrueTimeConfig, and TrueTimeException. These names replace the TrustedTime-prefixed types from versions through 1.0.0 without compatibility aliases. Equivalent built-in source configurations initialize idempotently; conflicting supplied options require disposal. Reading metadata distinguishes restored origin and unauthenticated provenance.

The initial target is all six Flutter platforms. Minimum declared SDK is Flutter 3.41.0/Dart 3.11.0; current qualification is pinned to Flutter 3.47.9. Android API 24, iOS 15, and macOS 12 are deployment floors. Android AGP/KGP/Gradle host combinations and Xcode 27.2 builds require recorded evidence. A passing core compiler check does not qualify an app build or device behavior.

NTS, timezone formatting helpers, OS background workers, private boot-identity APIs, and approximate wall-clock restart estimates are deferred. Normal publication requires the all-platform, provenance, privacy, namespace, repository, and owner-approval gates to pass, subject only to the documented historical and candidate-bound exception policies below.

## First-release corrections

Valid restored state may complete readiness while a query is pending; it cannot replace a fresh network anchor or survive invalidated restoration continuity. The cycle deadline closes sample collection and cancels pending work, then consensus evaluates samples already accepted before that cutoff. Disposal/continuity cancellation still discards the cycle. Named provider evidence is trimmed and excludes unknown case-insensitively throughout live and stored state; real names retain case sensitivity. NTP validates arguments/cancellation before transport setup and observes every response future on send failure and cleanup.

Release verification uses schema-2 repository metadata, canonical LF UTF-8 text and binary hashes, a tracked-input inventory, and evidence tied to the source digest. Generated wrappers and registrants are excluded. The runtime fingerprint ignores the exact development guard line when present. Normal candidate approval binds to the actual bytes selected by Pub. The published package workflow separately verifies that a clean consumer resolves the public version and passes the example tests on both pinned SDKs.

Full candidate verification reruns the pinned pub dry run and fingerprints the exact selected paths and bytes. Both candidate consumer evidence and owner approval must contain that digest. Representative release-build read latency and allocation measurements are required qualification evidence.

The [historical 2.0.7 publication-only exception](PUBLISHING.md#owner-exception-for-207)
skips recorded qualification and exact candidate digest selection in publication
preflight. Source and manifest integrity, the default registry target, and the
automated release workflow checks still apply.

Later publication exceptions require hash-verified owner archive approval tied
to the exact version and freshly selected candidate digest, a nonempty approval
reference, and an explicit list of waived gates. The owner approval gate cannot
waive itself. Only publication mode applies these waivers; ordinary candidate
verification remains strict. See [candidate-bound publication exceptions](PUBLISHING.md#candidate-bound-publication-exceptions).
