import 'dart:async';
import 'package:flutter_true_time/core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

class DiagnosticStore extends FakeStore {
  Object? error;
  Completer<Map<String, Object?>?>? pending;
  final started = Completer<void>();
  @override
  Future<Map<String, Object?>?> load() async {
    started.complete();
    if (pending != null) return pending!.future;
    if (error != null) throw error!;
    return record;
  }
}

class DiagnosticClock extends FakeClock {
  bool failNext = false;
  @override
  ClockSnapshot snapshot() {
    if (failNext) {
      failNext = false;
      throw StateError('secret validation failure');
    }
    return super.snapshot();
  }
}

void main() {
  late DiagnosticClock clock;
  late Map<String, Object?> seed;
  const policy = TrueTimeConfig(maxAnchorAge: Duration(seconds: 10));
  TrueTimeEngine engine(AnchorStore store, {FakeEpochProvider? epoch}) =>
      TrueTimeEngine(
        clock: clock,
        sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
        store: store,
        epochProvider: epoch ?? FakeEpochProvider(),
        foreground: false,
        autoRefresh: false,
        config: policy,
      );

  setUp(() async {
    clock = DiagnosticClock();
    final store = FakeStore();
    final first = engine(store);
    await first.sync();
    seed = Map.of(store.record!);
    await first.dispose();
    clock.session = 'new-process';
  });

  for (final reason in RestoreRejectionReason.values) {
    if (reason == RestoreRejectionReason.deadlineExceeded) continue;
    test(
      'reports sanitized $reason without granting an anchor or sequence',
      () async {
        final store = DiagnosticStore()..record = Map.of(seed);
        final epoch = FakeEpochProvider();
        switch (reason) {
          case RestoreRejectionReason.noEpoch:
            epoch.available = false;
          case RestoreRejectionReason.epochMismatch:
            epoch.boot = 'secret-other-boot';
          case RestoreRejectionReason.clockDomainMismatch:
            clock.domain = 'other-domain';
          case RestoreRejectionReason.policyChanged:
            store.record!['policy'] = 'secret-policy';
          case RestoreRejectionReason.evidenceMismatch:
            store.record!['sources'] = ['secret-source', 'b'];
          case RestoreRejectionReason.monotonicDiscontinuity:
            store.record!['monoUs'] = 100;
          case RestoreRejectionReason.expired:
            clock.advance(const Duration(seconds: 11));
          case RestoreRejectionReason.tooUncertain:
            store.record!['uncertaintyUs'] = 6000000;
          case RestoreRejectionReason.corrupt:
            store.record!['utcUs'] = 'secret-record';
          case RestoreRejectionReason.schemaUnsupported:
            store.record!['version'] = 3;
          case RestoreRejectionReason.storageUnavailable:
            store.error = StateError('secret-upstream');
          case RestoreRejectionReason.validationFailed:
            clock.failNext = true;
          case RestoreRejectionReason.deadlineExceeded:
            fail('handled separately');
        }
        store.record!['sequence'] = AnchorRecord.maxSequence;
        final e = engine(store, epoch: epoch);
        addTearDown(e.dispose);
        final events = <TimeEvent>[];
        final rejected = <RestoreRejectionReason>[];
        e.restoreRejections.listen(rejected.add);
        e.events.listen(events.add);
        await e.initialize();
        await Future<void>.delayed(Duration.zero);
        expect(e.estimate(), isNull);
        expect(rejected, [reason]);
        expect(events.map((v) => v.detail).join(), isNot(contains('secret')));
        final exceptional = [
          RestoreRejectionReason.corrupt,
          RestoreRejectionReason.schemaUnsupported,
          RestoreRejectionReason.storageUnavailable,
          RestoreRejectionReason.validationFailed,
        ].contains(reason);
        expect(
          events.any((v) => v.kind == TimeEventKind.storageFailed),
          exceptional,
        );
        epoch.available = true;
        await e.sync();
        expect(store.record!['sequence'], 1);
      },
    );
  }

  for (final mode in ['empty', 'valid', 'fresh', 'continuity', 'dispose']) {
    test('$mode restoration does not emit a rejection', () async {
      final store = DiagnosticStore();
      final blocked = !['empty', 'valid'].contains(mode);
      if (mode == 'valid') store.record = seed;
      if (blocked) store.pending = Completer();
      final e = engine(store);
      addTearDown(e.dispose);
      final events = <TimeEvent>[];
      final rejected = <RestoreRejectionReason>[];
      e.restoreRejections.listen(rejected.add);
      e.events.listen(events.add);
      final initialization = e.initialize();
      if (blocked) {
        await store.started.future;
        if (mode == 'fresh') await e.sync();
        if (mode == 'continuity') e.invalidateContinuity();
        if (mode == 'dispose') await e.dispose();
        store.pending!.completeError(StateError('secret-late-failure'));
      }
      await initialization;
      await Future<void>.delayed(Duration.zero);
      expect(rejected, isEmpty);
      expect(
        events.where((v) => v.kind == TimeEventKind.storageFailed),
        isEmpty,
      );
      if (mode == 'valid') expect(e.read().restoredFromStorage, isTrue);
    });
  }

  for (final version in [null, '2', -1, 2.5]) {
    test('malformed schema $version is corrupt', () async {
      final store = DiagnosticStore()
        ..record = (Map.of(seed)..['version'] = version);
      final e = engine(store);
      addTearDown(e.dispose);
      final events = <TimeEvent>[];
      final rejected = <RestoreRejectionReason>[];
      e.restoreRejections.listen(rejected.add);
      e.events.listen(events.add);
      await e.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(rejected, [RestoreRejectionReason.corrupt]);
    });
  }

  test('decode precedes epoch and policy validation', () async {
    final store = DiagnosticStore()
      ..record = (Map.of(seed)
        ..['version'] = 9
        ..['policy'] = 'changed');
    final e = engine(store, epoch: FakeEpochProvider()..available = false);
    addTearDown(e.dispose);
    final events = <TimeEvent>[];
    final rejected = <RestoreRejectionReason>[];
    e.restoreRejections.listen(rejected.add);
    e.events.listen(events.add);
    await e.initialize();
    await Future<void>.delayed(Duration.zero);
    expect(rejected.single, RestoreRejectionReason.schemaUnsupported);
  });

  test('projected uncertainty overflow is tooUncertain', () async {
    clock.samplingError = TrueTimeConfig.maximumUncertainty;
    final e = engine(DiagnosticStore()..record = seed);
    addTearDown(e.dispose);
    final events = <TimeEvent>[];
    final rejected = <RestoreRejectionReason>[];
    e.restoreRejections.listen(rejected.add);
    e.events.listen(events.add);
    await e.initialize();
    await Future<void>.delayed(Duration.zero);
    expect(rejected.single, RestoreRejectionReason.tooUncertain);
    expect(e.estimate(), isNull);
  });

  test('blocked load deadline reports once and ignores late result', () async {
    final deadlines = <void Function()>[];
    await runZoned(
      () async {
        final store = DiagnosticStore()..pending = Completer();
        final e = engine(store);
        addTearDown(e.dispose);
        final events = <TimeEvent>[];
        final rejected = <RestoreRejectionReason>[];
        e.restoreRejections.listen(rejected.add);
        e.events.listen(events.add);
        final initialization = e.initialize();
        await store.started.future;
        deadlines.last();
        await initialization;
        store.pending!.complete(seed);
        await Future<void>.delayed(Duration.zero);
        expect(rejected, [RestoreRejectionReason.deadlineExceeded]);
        expect(
          events.where((v) => v.kind == TimeEventKind.storageFailed),
          hasLength(1),
        );
        expect(e.estimate(), isNull);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createTimer(zone, duration, callback);
          if (duration > Duration.zero && duration <= policy.sourceTimeout) {
            deadlines.add(() {
              timer.cancel();
              zone.run(callback);
            });
          }
          return timer;
        },
      ),
    );
  });
}
