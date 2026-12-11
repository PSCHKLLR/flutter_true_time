import 'dart:async';
import 'dart:collection';
import 'package:flutter_true_time/core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

class RestoreClock extends FakeClock {
  int samples = 0;
  int? failAt;
  @override
  ClockSnapshot snapshot() {
    samples++;
    if (samples == failAt) throw StateError('secret clock failure');
    return super.snapshot();
  }
}

class BudgetEpoch extends FakeEpochProvider {
  @override
  Future<BootEpoch?> currentEpoch(ClockCapabilities clock) {
    final spent = Stopwatch()..start();
    while (spent.elapsed < const Duration(milliseconds: 2)) {}
    return super.currentEpoch(clock);
  }
}

class CountingStore extends FakeStore {
  int loads = 0;
  @override
  Future<Map<String, Object?>?> load() {
    loads++;
    return super.load();
  }
}

class UnreadableRecord extends MapBase<String, Object?> {
  @override
  Object? operator [](Object? key) =>
      throw StateError('secret lazy decode failure');
  @override
  void operator []=(String key, Object? value) =>
      throw UnsupportedError('read only');
  @override
  Iterable<String> get keys => const ['version'];
  @override
  void clear() => throw UnsupportedError('read only');
  @override
  Object? remove(Object? key) => throw UnsupportedError('read only');
}

void main() {
  late RestoreClock clock;
  late Map<String, Object?> seed;
  TrueTimeEngine engine(
    AnchorStore store, {
    BootEpochProvider? epoch,
    TrueTimeConfig config = const TrueTimeConfig(),
  }) => TrueTimeEngine(
    clock: clock,
    sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
    store: store,
    epochProvider: epoch ?? FakeEpochProvider(),
    config: config,
    foreground: false,
    autoRefresh: false,
  );
  setUp(() async {
    clock = RestoreClock();
    final store = FakeStore();
    final e = engine(store);
    await e.sync();
    seed = Map.of(store.record!)..['sequence'] = 77;
    await e.dispose();
    clock.samples = 0;
  });

  test('a paused diagnostics subscriber does not block disposal', () async {
    final e = engine(
      FakeStore()..record = seed,
      epoch: FakeEpochProvider()..boot = 'different',
    );
    final done = Completer<void>();
    final subscription = e.restoreRejections.listen(
      (_) {},
      onDone: done.complete,
    );
    subscription.pause();
    await e.initialize();
    await e.dispose().timeout(const Duration(seconds: 5));
    subscription.resume();
    await done.future.timeout(const Duration(seconds: 5));
  });

  test(
    'a throwing stored-map accessor retains legacy exception containment',
    () async {
      final e = engine(FakeStore()..record = UnreadableRecord());
      addTearDown(e.dispose);
      final events = <TimeEvent>[];
      e.events.listen(events.add);
      await e.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(
        events.where((v) => v.kind == TimeEventKind.storageFailed),
        hasLength(1),
      );
      expect(events.map((v) => v.detail).join(), isNot(contains('secret')));
      expect(e.estimate(), isNull);
    },
  );

  test(
    'normal rejection is opt-in and does not add a legacy failure event',
    () async {
      final e = engine(
        FakeStore()..record = seed,
        epoch: FakeEpochProvider()..boot = 'different',
      );
      addTearDown(e.dispose);
      final legacy = <TimeEvent>[], reasons = <RestoreRejectionReason>[];
      e.events.listen(legacy.add);
      e.restoreRejections.listen(reasons.add);
      await e.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(legacy, isEmpty);
      expect(reasons, [RestoreRejectionReason.epochMismatch]);
      expect(e.estimate(), isNull);
    },
  );

  for (final failAt in [1, 2]) {
    test(
      'restore snapshot failure $failAt retains 3.0 initialization containment',
      () async {
        clock.failAt = failAt;
        final store = FakeStore()..record = seed;
        final e = engine(store);
        addTearDown(e.dispose);
        final legacy = <TimeEvent>[], reasons = <RestoreRejectionReason>[];
        e.events.listen(legacy.add);
        e.restoreRejections.listen(reasons.add);
        await e.initialize();
        await Future<void>.delayed(Duration.zero);
        expect(
          legacy.where((v) => v.kind == TimeEventKind.storageFailed),
          hasLength(1),
        );
        expect(legacy.map((v) => v.detail).join(), isNot(contains('secret')));
        if (failAt == 1) {
          expect(reasons, [RestoreRejectionReason.validationFailed]);
          expect(e.estimate(), isNull);
        } else {
          expect(reasons, isEmpty);
          expect(e.read().restoredFromStorage, isTrue);
        }
        expect((await e.sync()).success, isTrue);
        expect(store.record!['sequence'], failAt == 1 ? 1 : 78);
      },
    );
  }

  test(
    'epoch budget exhausted before load keeps legacy storage failures silent',
    () async {
      final store = CountingStore()..record = seed;
      final e = engine(
        store,
        epoch: BudgetEpoch(),
        config: const TrueTimeConfig(sourceTimeout: Duration(microseconds: 1)),
      );
      addTearDown(e.dispose);
      final legacy = <TimeEvent>[], reasons = <RestoreRejectionReason>[];
      e.events.listen(legacy.add);
      e.restoreRejections.listen(reasons.add);
      await e.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(store.loads, 0);
      expect(reasons, [RestoreRejectionReason.deadlineExceeded]);
      expect(
        legacy.where((v) => v.kind == TimeEventKind.storageFailed),
        isEmpty,
      );
    },
  );

  for (final mode in ['overflow', 'baseRejected', 'expiredOverflow']) {
    test('$mode preserves 3.0 arithmetic failure event semantics', () async {
      clock.samplingError = TrueTimeConfig.maximumUncertainty;
      if (mode == 'expiredOverflow') clock.advance(const Duration(days: 2));
      final store = FakeStore()..record = Map.of(seed);
      if (mode == 'baseRejected') store.record!['uncertaintyUs'] = 6000000;
      final e = engine(store);
      addTearDown(e.dispose);
      final legacy = <TimeEvent>[], reasons = <RestoreRejectionReason>[];
      e.events.listen(legacy.add);
      e.restoreRejections.listen(reasons.add);
      await e.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(reasons, [
        mode == 'expiredOverflow'
            ? RestoreRejectionReason.expired
            : RestoreRejectionReason.tooUncertain,
      ]);
      expect(
        legacy.where((v) => v.kind == TimeEventKind.storageFailed),
        hasLength(mode == 'baseRejected' ? 0 : 1),
      );
      expect(e.estimate(), isNull);
    });
  }
}
