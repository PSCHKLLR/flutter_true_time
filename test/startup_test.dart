import 'dart:async';
import 'package:flutter_true_time/core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

class StartupStore extends FakeStore {
  final started = Completer<void>();
  final loaded = Completer<Map<String, Object?>?>();
  @override
  Future<Map<String, Object?>?> load() {
    started.complete();
    return loaded.future;
  }
}

class StartupEpoch implements BootEpochProvider {
  final result = Completer<BootEpoch?>();
  int calls = 0;
  @override
  Future<BootEpoch?> currentEpoch(ClockCapabilities clock) {
    calls++;
    return result.future;
  }
}

class _BudgetConsumingEpoch extends FakeEpochProvider {
  @override
  Future<BootEpoch?> currentEpoch(ClockCapabilities clock) {
    // Restoration measures elapsed time with a real Stopwatch. Consume more
    // than the one-microsecond test budget before returning any boot evidence.
    final elapsed = Stopwatch()..start();
    while (elapsed.elapsed < const Duration(milliseconds: 2)) {}
    return super.currentEpoch(clock);
  }
}

const _fixtureTimeout = Duration(seconds: 5);

void main() {
  test(
    'load timeout completes initialization while fresh time stays ready',
    () async {
      const sourceTimeout = Duration(seconds: 30);
      final expireLoad = Completer<void Function()>();
      final errors = await captureAsyncErrors(() async {
        await runZoned(
          () async {
            final store = StartupStore();
            final engine = TrueTimeEngine(
              clock: FakeClock(),
              sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
              store: store,
              epochProvider: _BudgetConsumingEpoch(),
              autoRefresh: false,
              config: const TrueTimeConfig(sourceTimeout: sourceTimeout),
            );
            addTearDown(engine.dispose);
            var initialized = false;
            final initialization = engine.initialize().then((_) {
              initialized = true;
            });
            final expire = await expireLoad.future.timeout(
              _fixtureTimeout,
              onTimeout: () =>
                  throw StateError('Restore never armed the load timeout'),
            );
            expect(
              (await engine.waitUntilReady()).restoredFromStorage,
              isFalse,
            );
            expect(initialized, isFalse);
            await store.started.future.timeout(_fixtureTimeout);
            expire();
            await initialization.timeout(_fixtureTimeout);
            store.loaded.completeError(StateError('late failed load'));
            await Future<void>.delayed(Duration.zero);
            expect(engine.isTrusted, isTrue);
          },
          zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, callback) {
              final timer = parent.createTimer(zone, duration, callback);
              // Epoch and query timers use the full source timeout. Only the
              // load timer uses the remaining part of that budget.
              if (!expireLoad.isCompleted &&
                  duration > const Duration(seconds: 5) &&
                  duration < sourceTimeout) {
                expireLoad.complete(() {
                  timer.cancel();
                  zone.run(callback);
                });
              }
              return timer;
            },
          ),
        );
      });
      expect(errors, isEmpty);
    },
  );

  test(
    'an exhausted epoch budget skips load and permits fresh readiness',
    () async {
      final store = StartupStore();
      final engine = TrueTimeEngine(
        clock: FakeClock(),
        sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
        store: store,
        epochProvider: _BudgetConsumingEpoch(),
        autoRefresh: false,
        config: const TrueTimeConfig(sourceTimeout: Duration(microseconds: 1)),
      );
      addTearDown(engine.dispose);
      await engine.initialize().timeout(_fixtureTimeout);
      expect(store.started.isCompleted, isFalse);
      expect((await engine.waitUntilReady()).restoredFromStorage, isFalse);
    },
  );

  test(
    'fresh readiness precedes epoch I/O while persistence joins it',
    () async {
      final clock = FakeClock(), epochs = StartupEpoch(), store = FakeStore();
      final a = FakeSource('a', 'a'), b = FakeSource('b', 'b');
      final e = TrueTimeEngine(
        clock: clock,
        sources: [a, b],
        store: store,
        epochProvider: epochs,
        autoRefresh: false,
      );
      addTearDown(e.dispose);
      final initialization = e.initialize();
      final work = e.sync();
      final ready = await e.waitUntilReady();
      expect(ready.restoredFromStorage, isFalse);
      expect(a.calls + b.calls, 2);
      expect(epochs.calls, 1);
      expect(store.record, isNull);
      epochs.result.complete(
        BootEpoch(
          id: 'boot',
          installationScope: 'installation',
          clockDomain: clock.domain,
        ),
      );
      expect((await work).success, isTrue);
      await initialization;
      expect((store.record!['epoch'] as Map)['id'], 'boot');
    },
  );
  for (final invalidate in [false, true]) {
    test('fresh startup wins blocked load (invalidate: $invalidate)', () async {
      final clock = FakeClock();
      final a = FakeSource('a', 'a'), b = FakeSource('b', 'b');
      final store = StartupStore();
      final engine = TrueTimeEngine(
        clock: clock,
        sources: [a, b],
        store: store,
        epochProvider: FakeEpochProvider(),
        autoRefresh: false,
      );
      addTearDown(engine.dispose);
      var initialized = false;
      final initialization = engine.initialize().then(
        (_) => initialized = true,
      );
      await store.started.future.timeout(_fixtureTimeout);
      expect((await engine.sync()).success, isTrue);
      expect(a.calls, 1);
      expect(b.calls, 1);
      expect(initialized, isFalse);
      final saved = Map<String, Object?>.from(store.record!);
      saved['utcUs'] = DateTime.utc(2030).microsecondsSinceEpoch;
      if (invalidate) engine.invalidateContinuity();
      store.loaded.complete(saved);
      await initialization;
      if (invalidate) {
        expect(engine.estimate(), isNull);
      } else {
        final ready = await engine.waitUntilReady();
        expect(ready.restoredFromStorage, isFalse);
        expect(ready.utc.year, 2026);
      }
    });
  }

  test(
    'disposal ends blocked restoration and observes its late failure',
    () async {
      final errors = await captureAsyncErrors(() async {
        final store = StartupStore();
        final e = TrueTimeEngine(
          clock: FakeClock(),
          sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
          store: store,
          epochProvider: FakeEpochProvider(),
          autoRefresh: false,
        );
        final initialization = e.initialize();
        await store.started.future.timeout(_fixtureTimeout);
        await e.sync();
        await e.dispose();
        await initialization;
        store.loaded.completeError(StateError('late storage failure'));
      });
      expect(errors, isEmpty);
    },
  );
}
