import 'dart:async';
import 'package:flutter_true_time/core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

class HintStore extends FakeStore {
  int loads = 0;
  final started = Completer<void>();
  Completer<Map<String, Object?>?>? pending;
  @override
  Future<Map<String, Object?>?> load() {
    loads++;
    if (!started.isCompleted) started.complete();
    return pending?.future ?? super.load();
  }
}

void main() {
  late FakeClock clock;
  late Map<String, Object?> seed;
  const policy = TrueTimeConfig();
  TrueTimeEngine engine(AnchorStore? store, {TrueTimeConfig config = policy}) =>
      TrueTimeEngine(
        clock: clock,
        sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
        store: store,
        config: config,
        autoRefresh: false,
        foreground: false,
      );

  setUp(() async {
    clock = FakeClock()..elapsed = const Duration(minutes: 15);
    final store = FakeStore();
    final first = engine(store);
    expect((await first.sync()).success, isTrue);
    seed = Map.of(store.record!);
    expect(seed['epoch'], isNull);
    await first.dispose();
    clock.session = 'restarted';
  });

  test(
    'epoch-less hint is a conditional edge, never projected or trusted',
    () async {
      final store = FakeStore()..record = seed;
      final e = engine(store);
      addTearDown(e.dispose);
      final events = <TimeEvent>[];
      e.events.listen(events.add);
      final first = (await e.loadAdvisoryHint())!;
      expect(
        first.recordedUtc,
        DateTime.fromMicrosecondsSinceEpoch(seed['utcUs'] as int, isUtc: true),
      );
      expect(
        first.recordedUncertainty,
        Duration(microseconds: seed['uncertaintyUs'] as int),
      );
      expect(
        first.conditionalLowerEdgeUtc,
        first.recordedUtc.subtract(first.recordedUncertainty),
      );
      expect(first.sourceIds, ['a', 'b']);
      expect(first.providerGroups, ['a', 'b']);
      expect(first.clockDomain, clock.domain);
      expect(first.isAuthenticated, isFalse);
      expect(first.hasVerifiedContinuity, isFalse);
      expect(first.isReplayProtected, isFalse);
      expect(() => first.sourceIds.add('x'), throwsUnsupportedError);
      clock.advance(const Duration(days: 400));
      expect(
        (await e.loadAdvisoryHint())!.conditionalLowerEdgeUtc,
        first.conditionalLowerEdgeUtc,
      );
      expect(e.estimate(), isNull);
      expect(e.isTrusted, isFalse);
      expect(() => e.now(), throwsA(isA<TrueTimeException>()));
      expect(() => e.read(), throwsA(isA<TrueTimeException>()));
      await expectLater(
        e.waitUntilReady(timeout: const Duration(milliseconds: 1)),
        throwsA(isA<TrueTimeException>()),
      );
      expect(events.where((v) => v.kind == TimeEventKind.restored), isEmpty);
    },
  );

  for (final mismatch in [
    'schema',
    'versionType',
    'domain',
    'policy',
    'sources',
    'groups',
    'mapping',
    'corrupt',
    'utc',
    'uncertainty',
  ]) {
    test('$mismatch record provides no hint', () async {
      final value = Map<String, Object?>.of(seed);
      switch (mismatch) {
        case 'schema':
          value['version'] = 9;
        case 'versionType':
          value['version'] = '2';
        case 'domain':
          value['clockDomain'] = 'other';
        case 'policy':
          value['policy'] = 'other';
        case 'sources':
          value['sources'] = ['other', 'b'];
        case 'groups':
          value['groups'] = ['other', 'b'];
        case 'mapping':
          value['groups'] = ['a'];
        case 'corrupt':
          value['monoUs'] = 'invalid';
        case 'utc':
          value['utcUs'] = -1;
        case 'uncertainty':
          value['uncertaintyUs'] = policy.maxUncertainty.inMicroseconds + 1;
      }
      final e = engine(FakeStore()..record = value);
      addTearDown(e.dispose);
      expect(await e.loadAdvisoryHint(), isNull);
      expect(e.estimate(), isNull);
    });
  }

  test(
    'disabled, empty, changed namespace, and inaccessible stores provide no hint',
    () async {
      for (final store in [null, FakeStore(), FakeStore()..fail = true]) {
        final e = engine(store);
        expect(await e.loadAdvisoryHint(), isNull);
        await e.dispose();
      }
      // A new namespace is a separate backend slot, never the original record.
      final original = engine(FakeStore()..record = seed),
          changed = engine(FakeStore());
      addTearDown(original.dispose);
      addTearDown(changed.dispose);
      expect(await original.loadAdvisoryHint(), isNotNull);
      expect(await changed.loadAdvisoryHint(), isNull);
    },
  );

  test('replayed hint never advances the write sequence', () async {
    final store = FakeStore()
      ..record = (Map.of(seed)..['sequence'] = AnchorRecord.maxSequence);
    final e = engine(store);
    addTearDown(e.dispose);
    final hint = await e.loadAdvisoryHint();
    expect(hint!.isReplayProtected, isFalse);
    expect((await e.sync()).success, isTrue);
    expect(store.record!['sequence'], 1);
    expect(await e.loadAdvisoryHint(), isNull);
    expect(e.read().restoredFromStorage, isFalse);
  });

  for (final race in ['fresh', 'continuity', 'dispose']) {
    test('$race supersedes a blocked hint read', () async {
      final store = HintStore()..pending = Completer();
      final e = engine(store);
      addTearDown(e.dispose);
      final hint = e.loadAdvisoryHint();
      await store.started.future;
      if (race == 'fresh') await e.sync();
      if (race == 'continuity') e.invalidateContinuity();
      if (race == 'dispose') await e.dispose();
      store.pending!.complete(seed);
      expect(await hint, isNull);
    });
  }

  test(
    'maximum portable uncertainty uses exact checked UTC subtraction',
    () async {
      const wide = TrueTimeConfig(
        maxUncertainty: TrueTimeConfig.maximumUncertainty,
      );
      final store = FakeStore();
      final first = engine(store, config: wide);
      await first.sync();
      await first.dispose();
      store.record!['uncertaintyUs'] =
          TrueTimeConfig.maximumUncertainty.inMicroseconds;
      final e = engine(store, config: wide);
      addTearDown(e.dispose);
      final hint = (await e.loadAdvisoryHint())!;
      final expected =
          BigInt.from(hint.recordedUtc.microsecondsSinceEpoch) -
          BigInt.from(hint.recordedUncertainty.inMicroseconds);
      expect(
        BigInt.from(hint.conditionalLowerEdgeUtc.microsecondsSinceEpoch),
        expected,
      );
      expect(hint.conditionalLowerEdgeUtc.isUtc, isTrue);
    },
  );

  test('hint load has one bounded deadline and ignores late data', () async {
    final deadlines = <void Function()>[];
    await runZoned(
      () async {
        final store = HintStore()..pending = Completer();
        final e = engine(store);
        addTearDown(e.dispose);
        final hint = e.loadAdvisoryHint();
        await store.started.future;
        expect(deadlines, hasLength(1));
        deadlines.single();
        expect(await hint, isNull);
        store.pending!.complete(seed);
        await Future<void>.delayed(Duration.zero);
        expect(e.estimate(), isNull);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createTimer(zone, duration, callback);
          if (duration == policy.sourceTimeout) {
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

  test(
    'retries share the actual pending read after caller deadlines',
    () async {
      final deadlines = <void Function()>[];
      await runZoned(
        () async {
          final store = HintStore()..pending = Completer();
          final e = engine(store);
          addTearDown(e.dispose);
          for (var i = 0; i < 5; i++) {
            final hint = e.loadAdvisoryHint();
            await store.started.future;
            deadlines.last();
            expect(await hint, isNull);
            expect(
              store.loads,
              1,
              reason: 'Timeout must not release backend ownership',
            );
          }
          store.pending!.complete(seed);
          await Future<void>.delayed(Duration.zero);
          expect(await e.loadAdvisoryHint(), isNotNull);
          expect(store.loads, 2);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            final timer = parent.createTimer(zone, duration, callback);
            if (duration == policy.sourceTimeout) {
              deadlines.add(() {
                timer.cancel();
                zone.run(callback);
              });
            }
            return timer;
          },
        ),
      );
    },
  );
}
