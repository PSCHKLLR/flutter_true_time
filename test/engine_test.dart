import 'dart:async';
import 'package:test/test.dart';
import 'package:flutter_true_time/core.dart';
import 'helpers.dart';

class _CustomSource extends FakeSource {
  _CustomSource(super.id, super.providerGroup, this.endpoint);

  @override
  final String endpoint;
}

class _PublicationClock extends FakeClock {
  int reads = 0;
  void Function()? atPublication;

  @override
  ClockSnapshot snapshot() {
    // Initial sample, two query/receipt pairs, reference, publication.
    if (++reads == 7) atPublication?.call();
    return super.snapshot();
  }
}

class _FuturePairingSource extends FakeSource {
  _FuturePairingSource() : super('future', 'future');

  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) async {
    final sample = await super.query(
      clock,
      timeout,
      cancellation: cancellation,
    );
    final future = sample.at.elapsed + const Duration(seconds: 1);
    return TimeSample(
      utc: sample.utc.add(const Duration(seconds: 1)),
      at: ClockSnapshot(future, sample.at.sessionId),
      uncertainty: sample.uncertainty,
      endpointIdentity: sample.endpointIdentity,
    );
  }
}

class _AdvanceAfterQuery extends FakeSource {
  _AdvanceAfterQuery(this.advance) : super('advance', 'other');
  final void Function() advance;

  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) async {
    advance();
    return super.query(clock, timeout, cancellation: cancellation);
  }
}

void main() {
  late FakeClock clock;
  late FakeSource a, b;
  late TrueTimeEngine engine;
  setUp(() {
    clock = FakeClock();
    a = FakeSource('a', 'provider-a');
    b = FakeSource('b', 'provider-b');
    engine = TrueTimeEngine(sources: [a, b], clock: clock, autoRefresh: false);
  });
  tearDown(() => engine.dispose());
  test('unavailable clock never falls back to system time', () {
    expect(engine.estimate(), isNull);
    expect(engine.now, throwsA(isA<TrueTimeException>()));
  });
  test(
    'offline hour advances UTC and increases uncertainty by 100 ppm',
    () async {
      expect((await engine.sync()).success, isTrue);
      final initial = engine.read();
      clock.advance(const Duration(hours: 1));
      final next = engine.read();
      expect(next.utc.difference(initial.utc), const Duration(hours: 1));
      expect(
        next.uncertainty - initial.uncertainty,
        const Duration(milliseconds: 360),
      );
      expect(next.utc.isUtc, isTrue);
      expect(next.sourceCount, 2);
      expect(next.providerGroupCount, 2);
    },
  );
  group('refresh publication policy', () {
    const policy = TrueTimeConfig(
      maxUncertainty: Duration(milliseconds: 20),
      driftPpm: 0,
    );
    late _PublicationClock probe;
    late FakeScheduler scheduler;
    late FakeStore store;
    TrueTimeEngine create({bool auto = false}) {
      final subject = TrueTimeEngine(
        sources: [a, b],
        clock: probe,
        config: policy,
        scheduler: scheduler,
        store: store,
        epochProvider: FakeEpochProvider(),
        autoRefresh: auto,
      );
      addTearDown(subject.dispose);
      return subject;
    }

    setUp(() {
      probe = _PublicationClock()
        ..samplingError = const Duration(milliseconds: 1);
      scheduler = FakeScheduler();
      store = FakeStore();
    });

    test(
      'rejects one microsecond over, retries and accepts equality backwards',
      () async {
        final subject = create(auto: true);
        expect((await subject.sync()).success, isTrue);
        final before = subject.read();
        expect(before.uncertainty, const Duration(milliseconds: 13));
        final saved = store.record;
        final events = <TimeEventKind>[];
        subject.events.listen((event) => events.add(event.kind));
        a.width = b.width = const Duration(microseconds: 17001);
        a.offset = b.offset = const Duration(seconds: -1);
        probe.reads = 0;
        final result = await subject.sync();
        expect(probe.reads, 7);
        await Future<void>.delayed(Duration.zero);
        expect(result.success, isFalse);
        expect(result.error?.code, 'staleRefresh');
        expect(subject.status.lastError?.code, 'staleRefresh');
        expect(result.failures, isEmpty);
        expect(subject.now(), before.utc);
        expect(store.record, same(saved));
        expect(events, contains(TimeEventKind.syncFailed));
        expect(events, isNot(contains(TimeEventKind.synchronized)));
        expect(scheduler.delay, lessThanOrEqualTo(const Duration(seconds: 1)));
        a.width = b.width = const Duration(milliseconds: 17);
        expect((await subject.sync()).success, isTrue);
        expect(subject.read().uncertainty, policy.maxUncertainty);
        expect(subject.now(), before.utc.subtract(const Duration(seconds: 1)));
        expect(subject.status.lastError, isNull);
        expect(store.record!['sequence'], 2);
        expect(scheduler.delay, policy.refreshInterval);
      },
    );

    test('retains expiry and restores the ready record offline', () async {
      final subject = create();
      expect((await subject.sync()).success, isTrue);
      final expiry = scheduler.callback;
      expect(expiry, isNotNull);
      final before = subject.now();
      a.width = b.width = const Duration(milliseconds: 18);
      expect((await subject.sync()).error?.code, 'staleRefresh');
      expect(scheduler.callback, same(expiry));
      await subject.dispose();
      probe.session = 'restart';
      a.error = b.error = StateError('offline');
      final restarted = create();
      await restarted.initialize();
      expect(restarted.read().restoredFromStorage, isTrue);
      expect(restarted.now(), before);
    });

    test(
      'publishes labeled stale estimates on cold start and stale refresh',
      () async {
        final subject = create();
        a.width = b.width = const Duration(milliseconds: 18);
        for (final seconds in [0, 1]) {
          a.offset = b.offset = Duration(seconds: seconds);
          expect((await subject.sync()).success, isTrue);
          final reading = subject.read();
          expect(reading.availability, TimeAvailability.stale);
          expect(reading.utc, DateTime.utc(2026, 11, 11, 0, 0, seconds));
          expect(store.record!['sequence'], seconds + 1);
        }
      },
    );

    for (final expired in [false, true]) {
      test('incumbent age at publication, expired=$expired', () async {
        final subject = create();
        expect((await subject.sync()).success, isTrue);
        probe.advance(policy.maxAnchorAge);
        a.width = b.width = const Duration(milliseconds: 18);
        probe.reads = 0;
        probe.atPublication = () {
          if (expired) probe.advance(const Duration(microseconds: 1));
        };
        final result = await subject.sync();
        expect(result.success, expired);
        expect(
          subject.read().availability,
          expired ? TimeAvailability.stale : TimeAvailability.ready,
        );
        expect(store.record!['sequence'], expired ? 2 : 1);
      });
    }

    test('invalidation at publication discards both anchors', () async {
      final subject = create();
      expect((await subject.sync()).success, isTrue);
      final saved = store.record;
      a.width = b.width = const Duration(milliseconds: 18);
      probe.reads = 0;
      probe.atPublication = subject.invalidateContinuity;
      expect((await subject.sync()).error?.code, 'continuityLost');
      expect(subject.estimate(), isNull);
      expect(store.record, same(saved));
    });
  });

  for (final loseSession in [false, true]) {
    test(
      'refresh publication failure with session loss = $loseSession',
      () async {
        final probe = _PublicationClock();
        final store = FakeStore();
        final subject = TrueTimeEngine(
          sources: [a, b],
          clock: probe,
          store: store,
          autoRefresh: false,
        );
        addTearDown(subject.dispose);
        expect((await subject.sync()).success, isTrue);
        final before = subject.now();
        final saved = store.record;
        expect(saved, isNotNull);
        final events = <TimeEventKind>[];
        subject.events.listen((event) => events.add(event.kind));
        a.offset = b.offset = const Duration(hours: 1);
        probe.reads = 0;
        probe.atPublication = () {
          if (!loseSession) throw StateError('transient read failure');
          probe.session = 'new session';
        };
        final result = await subject.sync();
        await Future<void>.delayed(Duration.zero);
        expect(result.success, isFalse);
        expect(events, contains(TimeEventKind.syncFailed));
        expect(events, isNot(contains(TimeEventKind.synchronized)));
        expect(store.record, same(saved));
        if (loseSession) {
          expect(events, contains(TimeEventKind.continuityLost));
          expect(subject.estimate(), isNull);
        } else {
          expect(subject.now(), before);
        }
      },
    );
  }
  test('failed refresh retains a ready anchor', () async {
    await engine.sync();
    final before = engine.now();
    a.error = b.error = StateError('offline');
    expect((await engine.sync()).success, isFalse);
    expect(engine.now(), before);
    expect(engine.status.lastError, isNotNull);
  });
  test(
    'stale accuracy blocks strict reads but retains labeled estimates',
    () async {
      await engine.sync();
      clock.advance(const Duration(hours: 15));
      expect(engine.read().availability, TimeAvailability.stale);
      expect(engine.now, throwsA(isA<TrueTimeException>()));
    },
  );
  test('age policy independently expires an anchor', () async {
    final ageEngine = TrueTimeEngine(
      sources: [a, b],
      clock: clock,
      autoRefresh: false,
      config: const TrueTimeConfig(driftPpm: 0),
    );
    addTearDown(ageEngine.dispose);
    await ageEngine.sync();
    clock.advance(const Duration(hours: 25));
    expect(ageEngine.read().availability, TimeAvailability.stale);
  });
  test('epoch change invalidates even when new uptime is larger', () async {
    await engine.sync();
    clock.session = 'reboot';
    clock.advance(const Duration(days: 10));
    expect(engine.estimate(), isNull);
  });
  test(
    'regression after a read invalidates even above original anchor',
    () async {
      await engine.sync();
      clock.advance(const Duration(hours: 2));
      engine.read();
      clock.elapsed = const Duration(hours: 1);
      expect(engine.estimate(), isNull);
    },
  );
  test('suspend-safe native clock preserves elapsed time', () async {
    await engine.sync();
    engine.suspend();
    clock.advance(const Duration(hours: 1));
    expect(engine.now(), DateTime.utc(2026, 11, 11, 1));
  });
  test('session-only clock is unavailable through suspension', () async {
    clock.includesSleep = false;
    await engine.sync();
    engine.suspend();
    expect(engine.estimate(), isNull);
    engine.resume();
    await engine.sync();
    expect(engine.isTrusted, isTrue);
  });
  test('rogue outlier does not shift accepted consensus', () async {
    final outlier = FakeSource(
      'rogue',
      'rogue',
      offset: const Duration(days: 2),
    );
    final e = TrueTimeEngine(
      sources: [a, b, outlier],
      clock: clock,
      autoRefresh: false,
    );
    addTearDown(e.dispose);
    expect((await e.sync()).success, isTrue);
    expect(e.now(), DateTime.utc(2026, 11, 11));
    expect(e.read().sourceIds, ['a', 'b']);
  });
  test('same-provider sources fail diversity', () async {
    final e = TrueTimeEngine(
      sources: [a, FakeSource('c', 'provider-a')],
      clock: clock,
      autoRefresh: false,
    );
    addTearDown(e.dispose);
    expect((await e.sync()).success, isFalse);
  });
  test('empty and unknown provider groups do not satisfy diversity', () async {
    final e = TrueTimeEngine(
      sources: [FakeSource('x', ''), FakeSource('y', 'unknown')],
      clock: clock,
      autoRefresh: false,
    );
    addTearDown(e.dispose);
    expect((await e.sync()).success, isFalse);
  });
  test('blank source IDs fail construction before queries or writes', () {
    final store = FakeStore();
    for (final id in ['', ' ', '\t\n\u00a0']) {
      final source = _CustomSource(id, 'provider-a', 'endpoint-a');
      expect(
        () => TrueTimeEngine(sources: [source, b], clock: clock),
        throwsArgumentError,
      );
      expect(
        () => TrueTimeEngine(sources: [source, b], clock: clock, store: store),
        throwsArgumentError,
      );
      expect(source.calls, 0);
      expect(b.calls, 0);
      expect(store.record, isNull);
    }
  });
  test('persistence requires a nonempty clock domain', () {
    clock.domain = '';
    final inMemory = TrueTimeEngine(sources: [a, b], clock: clock);
    addTearDown(inMemory.dispose);
    expect(
      () => TrueTimeEngine(sources: [a, b], clock: clock, store: FakeStore()),
      throwsArgumentError,
    );
  });
  test('duplicate endpoints are rejected before querying', () {
    expect(
      () => TrueTimeEngine(sources: [a, a], clock: clock),
      throwsArgumentError,
    );
  });
  test('equally supported disjoint clusters fail', () async {
    final e = TrueTimeEngine(
      sources: [
        a,
        b,
        FakeSource('c', 'c', offset: const Duration(seconds: 10)),
        FakeSource('d', 'd', offset: const Duration(seconds: 10)),
      ],
      clock: clock,
      autoRefresh: false,
    );
    addTearDown(e.dispose);
    final result = await e.sync();
    expect(result.error?.code, 'ambiguousConsensus');
    expect(e.estimate(), isNull);
  });
  test('concurrent callers share one query cycle', () async {
    a.gate = Completer<void>();
    final first = engine.sync(), second = engine.sync();
    expect(identical(first, second), isTrue);
    a.gate!.complete();
    await first;
    expect(a.calls, 1);
    expect(b.calls, 1);
  });
  test(
    'deadline bounds synchronization and late samples cannot overwrite state',
    () async {
      final gate = Completer<void>();
      a.gate = gate;
      final e = TrueTimeEngine(
        sources: [a, b],
        clock: clock,
        autoRefresh: false,
        config: const TrueTimeConfig(
          syncDeadline: Duration(milliseconds: 20),
          sourceTimeout: Duration(seconds: 1),
        ),
      );
      addTearDown(e.dispose);
      expect((await e.sync()).success, isFalse);
      a.gate = null;
      await e.sync();
      final before = e.now();
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(e.now(), before);
    },
  );
  test('invalidation rejects an in-flight cycle', () async {
    a.gate = Completer<void>();
    final work = engine.sync();
    engine.invalidateContinuity();
    a.gate!.complete();
    expect((await work).success, isFalse);
    expect(engine.estimate(), isNull);
  });
  test('new synchronization can correct UTC backward', () async {
    a.offset = b.offset = const Duration(seconds: 10);
    await engine.sync();
    final before = engine.now();
    a.offset = b.offset = Duration.zero;
    await engine.sync();
    expect(engine.now().isBefore(before), isTrue);
  });
  test('storage failure does not discard an in-memory anchor', () async {
    final e = TrueTimeEngine(
      sources: [a, b],
      clock: clock,
      store: FakeStore()..fail = true,
      autoRefresh: false,
    );
    addTearDown(e.dispose);
    await e.initialize();
    await e.sync();
    expect(e.isTrusted, isTrue);
  });
  test(
    'changed boot epoch rejects a stored anchor despite process restart',
    () async {
      final store = FakeStore();
      final first = TrueTimeEngine(
        sources: [a, b],
        clock: clock,
        store: store,
        epochProvider: FakeEpochProvider(),
        autoRefresh: false,
      );
      await first.sync();
      await first.dispose();
      clock.session = 'new-process';
      a.error = b.error = StateError('offline');
      final second = TrueTimeEngine(
        sources: [a, b],
        clock: clock,
        store: store,
        epochProvider: FakeEpochProvider()..boot = 'boot-2',
        autoRefresh: false,
      );
      addTearDown(second.dispose);
      await second.initialize();
      await second.sync();
      expect(second.estimate(), isNull);
    },
  );
  test(
    'readiness has a typed timeout and cleans up its subscription',
    () async {
      a.error = b.error = StateError('offline');
      await expectLater(
        engine.waitUntilReady(timeout: const Duration(milliseconds: 20)),
        throwsA(
          isA<TrueTimeException>().having((e) => e.code, 'code', 'notReady'),
        ),
      );
    },
  );
  test(
    'disposed engine releases a pending sync and rejects further operations',
    () async {
      a.gate = Completer<void>();
      final work = engine.sync();
      await engine.dispose();
      expect((await work).error?.code, 'disposed');
      expect(engine.now, throwsA(isA<TrueTimeException>()));
      a.gate!.complete();
      await engine.dispose();
    },
  );
  test('configuration rejects nonfinite drift and invalid quorum', () {
    expect(
      () => const TrueTimeConfig(driftPpm: double.infinity).validate(),
      throwsArgumentError,
    );
    expect(
      () => const TrueTimeConfig(
        minimumSources: 1,
        minimumProviderGroups: 2,
      ).validate(),
      throwsArgumentError,
    );
  });
  test('refresh is scheduled and cancelled on disposal', () async {
    final scheduler = FakeScheduler();
    final e = TrueTimeEngine(
      sources: [a, b],
      clock: clock,
      scheduler: scheduler,
    );
    await e.sync();
    expect(scheduler.delay, const Duration(minutes: 30));
    await e.dispose();
    expect(scheduler.callback, isNull);
  });

  for (final futureFirst in [true, false]) {
    test(
      'future pairing cannot exclude a healthy alias (first: $futureFirst)',
      () async {
        final future = _FuturePairingSource()..resolvedIdentity = 'shared';
        a.resolvedIdentity = 'shared';
        final other = _AdvanceAfterQuery(
          () => clock.advance(const Duration(seconds: 2)),
        );
        final e = TrueTimeEngine(
          sources: [
            if (futureFirst) future,
            a,
            if (!futureFirst) future,
            other,
          ],
          clock: clock,
          config: const TrueTimeConfig(maxConcurrentSources: 1),
          autoRefresh: false,
        );
        addTearDown(e.dispose);
        final outcome = await e.sync();
        expect(outcome.success, isTrue);
        expect(outcome.failures, {'future': contains('invalidSample')});
        expect(e.read().sourceIds, ['a', 'advance']);
      },
    );
  }

  for (final regress in [true, false]) {
    test(
      'receipt clock continuity loss rejects collection (regress: $regress)',
      () async {
        clock.elapsed = const Duration(seconds: 1);
        final other = _AdvanceAfterQuery(() {
          if (regress) {
            clock.elapsed = Duration.zero;
          } else {
            clock.session = 'new session';
          }
        });
        final e = TrueTimeEngine(
          sources: [a, other],
          clock: clock,
          config: const TrueTimeConfig(maxConcurrentSources: 1),
          autoRefresh: false,
        );
        addTearDown(e.dispose);
        expect((await e.sync()).success, isFalse);
        expect(e.estimate(), isNull);
      },
    );
  }

  test('resolved DNS aliases cannot inflate a quorum', () async {
    a.resolvedIdentity = b.resolvedIdentity = 'udp:192.0.2.1:123';
    final outcome = await engine.sync();
    expect(outcome.success, isFalse);
    expect(
      outcome.failures.values.any((s) => s.contains('duplicateEndpoint')),
      isTrue,
    );
  });
  test(
    'corrupt persisted records cannot prevent fresh synchronization',
    () async {
      final store = FakeStore()
        ..record = {'version': 1, 'session': 'test-epoch', 'monoUs': 'invalid'};
      final e = TrueTimeEngine(
        sources: [a, b],
        clock: clock,
        store: store,
        epochProvider: FakeEpochProvider(),
        autoRefresh: false,
      );
      addTearDown(e.dispose);
      await e.initialize();
      await e.sync();
      expect(e.isTrusted, isTrue);
    },
  );
  test(
    'custom IDs round-trip exactly through persistence and restore',
    () async {
      const ids = [' Time A ', 'Time A'];
      final store = FakeStore();
      TrueTimeEngine create() => TrueTimeEngine(
        sources: [
          _CustomSource(ids[0], 'provider-a', 'endpoint-a'),
          _CustomSource(ids[1], 'provider-b', 'endpoint-b'),
        ],
        clock: clock,
        store: store,
        epochProvider: FakeEpochProvider(),
        foreground: false,
        autoRefresh: false,
      );

      final writer = create();
      addTearDown(writer.dispose);
      expect((await writer.sync()).success, isTrue);
      expect(writer.read().sourceIds, ids);
      expect(AnchorRecord.fromMap(store.record!).sourceIds, ids);

      final reader = create();
      addTearDown(reader.dispose);
      await reader.initialize();
      final reading = reader.read();
      expect(reading.restoredFromStorage, isTrue);
      expect(reading.sourceIds, ids);
    },
  );
  test(
    'valid persisted state restores only in the same injected epoch',
    () async {
      final store = FakeStore();
      final first = TrueTimeEngine(
        sources: [a, b],
        clock: clock,
        store: store,
        epochProvider: FakeEpochProvider(),
        autoRefresh: false,
      );
      await first.sync();
      await first.dispose();
      a.error = b.error = StateError('offline');
      clock.advance(const Duration(minutes: 1));
      final second = TrueTimeEngine(
        sources: [a, b],
        clock: clock,
        store: store,
        epochProvider: FakeEpochProvider(),
        autoRefresh: false,
      );
      addTearDown(second.dispose);
      await second.initialize();
      await second.sync();
      expect(second.now(), DateTime.utc(2026, 11, 11, 0, 1));
    },
  );
  test('source concurrency never exceeds the configured bound', () async {
    final gate = Completer<void>();
    final pool = List.generate(
      6,
      (i) => FakeSource('source$i', 'provider$i')..gate = gate,
    );
    final e = TrueTimeEngine(
      sources: pool,
      clock: clock,
      autoRefresh: false,
      config: const TrueTimeConfig(maxConcurrentSources: 2),
    );
    addTearDown(e.dispose);
    final work = e.sync();
    await Future<void>.delayed(Duration.zero);
    expect(pool.where((s) => s.calls > 0).length, 2);
    gate.complete();
    expect((await work).success, isTrue);
    expect(pool.every((s) => s.calls == 1), isTrue);
  });
}
