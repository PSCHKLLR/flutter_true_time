import 'dart:async';
import 'dart:math';
import 'package:flutter_true_time/core.dart';
import 'package:flutter_true_time/src/source_timeout.dart';
import 'package:test/test.dart';
import 'helpers.dart';

// Deliberately performs synchronous work so the deadline Timer cannot run.
class BudgetBurningSource extends FakeSource {
  BudgetBurningSource({this.microtasks = false, this.pending})
    : super('slow', 'slow');
  final bool microtasks;
  final Completer<TimeSample>? pending;
  final cancelled = Completer<String>();

  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) {
    cancellation!.onCancel(() => cancelled.complete(cancellation.reason));
    final watch = Stopwatch()..start();
    if (microtasks) {
      return _starveTimers(watch, clock, timeout, cancellation);
    }
    while (watch.elapsed < const Duration(milliseconds: 150)) {}
    return pending?.future ??
        super.query(clock, timeout, cancellation: cancellation);
  }

  Future<TimeSample> _starveTimers(
    Stopwatch watch,
    MonotonicClock clock,
    Duration timeout,
    CancellationSignal signal,
  ) async {
    while (watch.elapsed < const Duration(milliseconds: 100)) {
      await Future<void>.value();
    }
    return super.query(clock, timeout, cancellation: signal);
  }
}

class _ThrowingSource extends FakeSource {
  _ThrowingSource() : super('throws', 'throws');

  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) => throw StateError('synchronous failure');
}

void main() {
  for (final conflict in ['none', 'time', 'group']) {
    test('resolved aliases in any completion order ($conflict)', () async {
      for (final order in ['abc', 'acb', 'bac', 'bca', 'cab', 'cba']) {
        final a = FakeSource('a', 'g1')..resolvedIdentity = 'Shared';
        final b = FakeSource('b', conflict == 'group' ? 'g3' : ' g1 ')
          ..resolvedIdentity = 'shared'
          ..offset = conflict == 'time'
              ? const Duration(hours: 1)
              : const Duration(milliseconds: 5);
        final c = FakeSource('c', 'g2');
        final sources = [a, b, c];
        for (final source in sources) {
          source.gate = Completer<void>();
        }
        final engine = TrueTimeEngine(
          sources: sources,
          clock: FakeClock(),
          autoRefresh: false,
        );
        addTearDown(engine.dispose);
        final result = engine.sync();
        for (final id in order.split('')) {
          await Future<void>.delayed(Duration.zero);
          sources.singleWhere((source) => source.id == id).gate!.complete();
        }
        final outcome = await result;
        if (conflict == 'none') {
          expect(outcome.success, isTrue, reason: order);
          expect(engine.read().sourceIds, ['a', 'c']);
          expect(engine.read().providerGroups, ['g1', 'g2']);
          expect(engine.now(), DateTime.utc(2026, 11, 11));
          expect(outcome.failures.keys, ['b']);
        } else {
          expect(outcome.error?.code, 'noConsensus', reason: order);
          expect(outcome.failures.keys, ['a', 'b']);
        }
        expect(
          outcome.failures.values,
          everyElement(contains('duplicateEndpoint')),
        );
      }
    });
  }

  test('source-count limit is explicit and inclusive', () async {
    final sources = List.generate(
      TrueTimeEngine.maximumSources + 1,
      (i) => FakeSource('s$i', i.isEven ? 'a' : 'b'),
    );
    expect(() => TrueTimeEngine(sources: sources), throwsArgumentError);
    final engine = TrueTimeEngine(
      sources: sources.take(TrueTimeEngine.maximumSources).toList(),
      clock: FakeClock(),
      autoRefresh: false,
    );
    addTearDown(engine.dispose);
    expect((await engine.sync()).success, isTrue);
    expect(engine.read().sourceCount, TrueTimeEngine.maximumSources);
  });

  test(
    'source timer gets the remainder and equality at receipt expires',
    () async {
      const timeout = Duration(seconds: 3);
      var elapsed = const Duration(seconds: 1);
      final signal = CancellationSignal();
      final pending = Completer<int>();
      late Duration delay;
      final work = runZoned(
        () => awaitSource(
          pending.future,
          timeout: timeout,
          elapsed: () => elapsed,
          signal: signal,
          checkCycle: () {},
        ),
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            delay = duration;
            return parent.createTimer(zone, duration, callback);
          },
        ),
      );
      expect(delay, const Duration(seconds: 2));
      elapsed = timeout;
      pending.complete(1);
      await expectLater(
        work,
        throwsA(
          isA<TrueTimeException>().having(
            (e) => e.code,
            'code',
            'sourceTimeout',
          ),
        ),
      );
      expect(signal.reason, 'sourceTimeout');
    },
  );

  const shortSource = TrueTimeConfig(
    maxConcurrentSources: 1,
    sourceTimeout: Duration(milliseconds: 30),
    syncDeadline: Duration(seconds: 2),
  );
  test(
    'synchronous throw releases the only permit for a timely pair',
    () async {
      final engine = TrueTimeEngine(
        clock: FakeClock(),
        sources: [
          _ThrowingSource(),
          FakeSource('a', 'a'),
          FakeSource('b', 'b'),
        ],
        config: shortSource,
        autoRefresh: false,
      );
      addTearDown(engine.dispose);
      final result = await engine.sync();
      expect(result.failures['throws'], contains('synchronous failure'));
      expect(engine.read().sourceIds, ['a', 'b']);
    },
  );

  for (final microtasks in [false, true]) {
    for (final alternate in [false, true]) {
      test(
        'source cutoff with microtasks=$microtasks, alternate=$alternate',
        () async {
          final slow = BudgetBurningSource(microtasks: microtasks);
          final engine = TrueTimeEngine(
            clock: FakeClock(),
            sources: [
              FakeSource('a', 'a'),
              slow,
              if (alternate) FakeSource('b', 'b'),
            ],
            config: shortSource,
            autoRefresh: false,
          );
          addTearDown(engine.dispose);
          final result = await engine.sync();
          expect(result.failures.keys, ['slow']);
          expect(
            result.failures['slow'],
            contains('TrueTimeException(sourceTimeout)'),
          );
          expect(await slow.cancelled.future, 'sourceTimeout');
          expect(result.success, alternate);
          if (alternate) {
            expect(engine.read().sourceIds, ['a', 'b']);
          } else {
            expect(result.error?.code, 'noConsensus');
            expect(engine.estimate(), isNull);
          }
        },
      );
    }
  }

  test(
    'overrun owns its permit until late error, then waiters get a full budget',
    () async {
      final errors = await captureAsyncErrors(() async {
        final pending = Completer<TimeSample>();
        final slow = BudgetBurningSource(pending: pending);
        final a = FakeSource('a', 'a');
        final engine = TrueTimeEngine(
          clock: FakeClock(),
          sources: [slow, a, FakeSource('b', 'b')],
          config: shortSource,
          autoRefresh: false,
        );
        addTearDown(engine.dispose);
        final work = engine.sync();
        expect(await slow.cancelled.future, 'sourceTimeout');
        await Future<void>.delayed(shortSource.sourceTimeout * 2);
        expect(a.calls, 0);
        pending.completeError(StateError('late'));
        expect((await work).success, isTrue);
        expect(engine.read().sourceIds, ['a', 'b']);
      });
      expect(errors, isEmpty);
    },
  );

  for (final retainQuorum in [false, true]) {
    test(
      'elapsed budget rejects late immediate samples; retain quorum=$retainQuorum',
      () async {
        final pending = List.generate(
          100,
          (i) => FakeSource('later$i', 'later'),
        );
        final sources = <FakeSource>[
          if (retainQuorum) ...[FakeSource('a', 'a'), FakeSource('b', 'b')],
          BudgetBurningSource(),
          ...pending,
        ];
        final engine = TrueTimeEngine(
          sources: sources,
          clock: FakeClock(),
          autoRefresh: false,
          config: const TrueTimeConfig(
            maxConcurrentSources: 1,
            syncDeadline: Duration(milliseconds: 100),
          ),
        );
        addTearDown(engine.dispose);
        final outcome = await engine.sync();
        expect(outcome.success, retainQuorum);
        final slow = sources.whereType<BudgetBurningSource>().single;
        expect(slow.calls, 1);
        expect(await slow.cancelled.future, 'deadline');
        expect(outcome.failures['slow'], contains('deadline'));
        expect(pending.every((source) => source.calls == 0), isTrue);
        if (retainQuorum) {
          expect(engine.read().sourceIds, ['a', 'b']);
        } else {
          expect(engine.estimate(), isNull);
        }
      },
    );
  }

  test('large immediate collection yields to lifecycle callbacks', () async {
    final sources = List.generate(
      TrueTimeEngine.maximumSources,
      (i) => FakeSource('s$i', i.isEven ? 'a' : 'b'),
    );
    final engine = TrueTimeEngine(
      sources: sources,
      clock: FakeClock(),
      autoRefresh: false,
      config: const TrueTimeConfig(maxConcurrentSources: 1),
    );
    addTearDown(engine.dispose);
    final sync = engine.sync();
    final interrupted = Completer<void>();
    Timer.run(() {
      engine.invalidateContinuity();
      interrupted.complete();
    });
    expect((await sync).success, isFalse);
    await interrupted.future;
    expect(
      sources.fold<int>(0, (sum, source) => sum + source.calls),
      lessThan(sources.length),
    );
    expect(engine.estimate(), isNull);
  });

  test('endpoint sweep matches exhaustive endpoint/span consensus', () async {
    final random = Random(20);
    for (var run = 0; run < 120; run++) {
      final sources = List.generate(
        2 + random.nextInt(11),
        (i) => FakeSource(
          's$i',
          ['a', 'b', 'unknown', ''][random.nextInt(4)],
          offset: Duration(microseconds: random.nextInt(25)),
          width: Duration(microseconds: random.nextInt(6)),
        ),
      );
      final intervals = sources
          .map(
            (s) => (
              source: s,
              low: s.offset.inMicroseconds - s.width.inMicroseconds,
              high: s.offset.inMicroseconds + s.width.inMicroseconds,
            ),
          )
          .toList();
      final endpoints =
          intervals.expand((i) => [i.low, i.high]).toSet().toList()..sort();
      final points = <int>[];
      for (var i = 0; i < endpoints.length; i++) {
        points.add(endpoints[i]);
        if (i + 1 < endpoints.length && endpoints[i + 1] - endpoints[i] > 1) {
          points.add((endpoints[i] + endpoints[i + 1]) ~/ 2);
        }
      }
      var best = 0;
      final winners = <List<({FakeSource source, int low, int high})>>[];
      for (final point in points) {
        final active = intervals
            .where((i) => i.low <= point && point <= i.high)
            .toList();
        final groups = active
            .map((i) => i.source.providerGroup)
            .where((g) => g.isNotEmpty && g != 'unknown')
            .toSet();
        if (active.length < 2 || groups.length < 2) continue;
        if (active.length > best) {
          best = active.length;
          winners.clear();
        }
        if (active.length == best) winners.add(active);
      }
      final engine = TrueTimeEngine(
        sources: sources,
        clock: FakeClock(),
        autoRefresh: false,
        config: const TrueTimeConfig(driftPpm: 0),
      );
      try {
        final outcome = await engine.sync();
        if (winners.isEmpty) {
          expect(outcome.error?.code, 'noConsensus', reason: 'fixture $run');
          continue;
        }
        final low = winners.first.map((i) => i.low).reduce(max);
        final high = winners.first.map((i) => i.high).reduce(min);
        final ambiguous = winners.any(
          (w) =>
              w.map((i) => i.low).reduce(max) > high ||
              w.map((i) => i.high).reduce(min) < low,
        );
        if (ambiguous) {
          expect(
            outcome.error?.code,
            'ambiguousConsensus',
            reason: 'fixture $run',
          );
        } else {
          expect(outcome.success, isTrue, reason: 'fixture $run');
          final reading = engine.read();
          expect(
            reading.sourceIds,
            winners.first.map((i) => i.source.id).toList()..sort(),
          );
          expect(
            reading.utc,
            DateTime.utc(
              2026,
              11,
              11,
            ).add(Duration(microseconds: (low + high) ~/ 2)),
          );
          expect(reading.uncertainty.inMicroseconds, (high - low + 1) ~/ 2);
        }
      } finally {
        await engine.dispose();
      }
    }
  });
}
