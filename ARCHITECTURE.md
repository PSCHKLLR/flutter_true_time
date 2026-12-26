# Architecture

The 3.1 persistence additions preserve the 3.0 implicit engine and store
interfaces through named extensions. Built-in instances own private state;
external implementations receive unavailable results. Typed restore rejection
reasons use a separate broadcast stream, leaving the legacy event enum and
constructor unchanged. Disposal closes both streams without waiting for paused
external subscribers.

The core transforms source intervals into an immutable UTC/monotonic anchor, with explicit ready/stale/unavailable state. Source samples and the common reference include local clock error; read uncertainty grows with drift and current sampling error. No wall clock advances an anchor.

Uncertainty sums are checked before arithmetic against the portable exact microsecond limit (2^53 - 1); unsupported projection fails explicitly. Consensus interval endpoints and midpoints use BigInt so wide intervals cannot wrap on native Dart or lose bits in JavaScript. Stored uncertainty must pass both codec range checks and restore policy checks before projection.

The engine owns one cancellable cycle and a bounded permit pool. Concurrent callers share work. Continuity loss cancels the old cycle; resume queues a replacement. Permits remain attached to actual source futures, so timed-out external code cannot silently create unbounded overlapping operations. Built-in UDP/HTTPS sources release owned resources on cancellation.

After acquiring a permit, the engine starts a separate Stopwatch immediately before invoking each source. It attaches permit cleanup to the actual future before checking the remaining time, arms a timer for that remainder and checks elapsed time again on success. An expired cycle takes precedence over a source timeout.

At most 1,024 configured sources are supported. Collection checks an independent Stopwatch budget before starting a query and after receiving a result, so an immediate-future chain cannot accept late evidence while starving the deadline Timer. Workers yield after 32 attempts. Accepted evidence finalizes using a sorted closed-endpoint sweep with incremental provider counts and ordered boundary multisets: O(n log n) work and O(n) retained state. Starts are applied before ends at a shared endpoint; unknown groups never supply diversity. Only the first maximum-support quorum is materialized, and equally supported disjoint intersections remain ambiguous. Finalization checks elapsed time but may finish a previously accepted quorum after collection expires.

Before replacing an anchor, the engine projects the candidate at the publication snapshot. For a stale candidate it also checks the current continuous anchor at that snapshot. A ready incumbent prevents replacement and persistence and triggers the existing refresh failure path.

The Flutter facade observes lifecycle state. Foreground scheduling is independent from clock continuity: native continuous anchors remain readable in the background, while session-only clocks invalidate. Injected wall-clock observations produce informational events only.

A separate foreground expiry task publishes age/drift availability transitions even when automatic refresh is disabled and no caller reads the clock. It searches the same strict policy thresholds and ceil-rounded drift used by reads, resamples on delivery, and retains one task per anchor/error bound. Long delays use one-day checkpoints to fit browser/native timers. New anchors, continuity loss, suspension, and disposal cancel or replace expiry work; resume resamples immediately. No wall clock projects UTC.

Scheduled task cancellation is best effort. Ownership is cleared and stale
callbacks are invalidated before calling an injected task. Cancellation
failures emit `schedulingFailed` while the engine is open. Disposal still
cancels lifetime and cycle work and closes the event stream.

Scheduler registration is optional maintenance: failures emit `schedulingFailed`, preserve network results and accepted anchors, and never strand cycle completers. Later sync/resume calls can register maintenance again. NTP receive callbacks contain synchronous transport failures, preserve their stacks, and check completion after injected code to tolerate cancellation races.

Optional persistence uses a typed version-2 complete record and a serialized backend. Matching clock domain, public boot evidence, installation scope, trust-policy fingerprint, accepted source/provider mapping, freshness, and uncertainty are required for restoration. A caller timeout never releases the actual writer queue. One namespace has one writer per isolate; share the backend object when multiple engines intentionally share state.

The optional MonotonicAnchorStore holds that writer slot across a durable read, comparison, and complete-record write. Matching verified epochs/domains/policies reject smaller monotonic points with storageStaleWrite. Equal and incomparable records follow invocation order; wrapping sequence numbers never order records. All access must use the same guard in one isolate. No native transactional compare-and-set or cross-process locking is assumed; separate foreground/headless processes still need exclusive ownership or separate namespaces.

Each shared writer retains one active snapshot and at most one pending snapshot. A newer save replaces the pending complete record and promptly fails the superseded caller with `storageSuperseded`; only an actual completed backend write succeeds. Pending replacements share a load barrier, so a load cannot run early merely because its preceding save was superseded. Loads wait for preceding writes or their replacement to settle; later writes can be active during the atomic backend read. Queue selection follows invocation order, independent of policy fingerprints or wrapping sequence numbers. Separate backend objects/namespaces remain independent; records are never merged across policies.

Only fully accepted restores advance the local write-sequence counter. Sequences are exact integers in 1..9007199254740991 across native and JavaScript consumers, wrapping to 1 at the limit. The writer queue preserves order across rollover; sequence values do not provide global ordering or rollback protection.

Initialization and synchronization join a shared, bounded epoch lookup within each continuity generation. Continuity loss replaces that lookup; late results from an older generation cannot populate the current epoch. A cycle deadline stops only that cycle's wait, while disposal releases all lifetime-bound lookup waiters.

Applications can explicitly retry an unavailable epoch lookup. Concurrent
retry, restore, and sync waits share the current generation's bounded attempt.
Successful evidence stays cached. A retry keeps the live anchor and never
rewrites an existing record. A later successful network sync can save the
recovered evidence.

Foreground initialization starts restoration and fresh synchronization concurrently. Transport collection and live readiness do not wait for epoch or storage I/O. Restoration shares one source-timeout budget across epoch lookup and load; initialization completes when this bounded attempt ends. Persistence joins the shared epoch lookup only within the cycle's remaining deadline, after publishing the fresh anchor. Late restoration cannot replace fresh time or cross continuity generations.

The advisory saved-time read is a separate bounded operation with no epoch lookup. It validates schema/domain/policy/evidence and exposes only original metadata and a checked conditional UTC lower edge; it cannot mutate the anchor or sequence. Fresh anchors, continuity changes, and disposal supersede it. No elapsed or wall-clock value advances the hint.

SecureAnchorStore serializes actual backend reads, writes, and explicit recovery. Recovery can delete only a recognized corrupt v2 anchor key once per cached object/isolate, with no interleaved fresh write. Unknown formats/schemas and native failures preserve data. Android dependency-wide reset and algorithm migration are disabled. Backend ownership survives caller timeout; external native writers and other isolates/processes remain outside that coordination.

Android's small Java bootstrap plugin reads BOOT_COUNT and an AtomicFile installation marker in noBackupFilesDir. Linux reads the kernel boot UUID. Other platforms use Dart-only registrations and deliberately report no verified restart epoch. Public hot-path clock sampling uses conditional FFI adapters; web imports neither sockets nor native FFI.

Each Windows/Linux/Android native clock owns one isolate-local scratch allocation. A NativeFinalizer releases unreachable storage, and construction failures release it immediately. Finalizable keeps the owner alive throughout synchronous FFI reads and prevents sending its pointer-bearing object graph to another isolate. Nested reads use temporary scratch with finally cleanup; ordinary reads reuse the owned buffer. Engines do not dispose injected clocks, so disposing one engine cannot invalidate another engine's shared clock. Native sampling also reuses one overhead Stopwatch, with a separate watch for nested reads. Snapshots remain immutable and include the same resolution-plus-measured-overhead uncertainty. See [measurement methods and ownership](docs/NATIVE_READ_PERFORMANCE.md).

SwiftPM/native Apple resources are supplied by the storage dependency; this package has no custom Swift binary or private sysctl. Final Apple privacy/resource behavior is an archive-level qualification gate.

A deadline closes sample collection. Valid collected evidence can still produce an anchor and queue its storage write. The cycle stops waiting at the deadline, and the serialized writer retains its position until the backend settles. Restoration can run alongside network work but never replaces a fresh anchor. Provider-group normalization is shared by live consensus and record validation. The tracked-source fingerprint normalizes text inputs. The candidate fingerprint uses exact bytes from the fresh Pub file list and binds the clean-consumer results and owner approval.
