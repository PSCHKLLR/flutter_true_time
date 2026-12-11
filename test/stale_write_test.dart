import 'dart:async';
import 'package:flutter_true_time/core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

Map<String, Object?> record(
  int mono, {
  int sequence = 1,
  String boot = 'boot',
  String scope = 'scope',
  String domain = 'domain',
  String policy = 'policy',
  bool epoch = true,
}) => AnchorRecord(
  utc: DateTime.utc(2026),
  monotonic: Duration(microseconds: mono),
  uncertainty: Duration.zero,
  clockDomain: domain,
  policyFingerprint: policy,
  sequence: sequence,
  sourceIds: ['a'],
  providerGroups: ['a'],
  epoch: epoch
      ? BootEpoch(id: boot, installationScope: scope, clockDomain: domain)
      : null,
).toMap();

class GuardBackend extends FakeStore {
  Completer<void>? block;
  final started = Completer<void>();
  int writes = 0;
  @override
  Future<void> save(Map<String, Object?> value) async {
    writes++;
    if (!started.isCompleted) started.complete();
    if (block != null) await block!.future;
    return super.save(value);
  }
}

void main() {
  final stale = isA<TrueTimeException>().having(
    (e) => e.code,
    'code',
    'storageStaleWrite',
  );
  test(
    'engine preserves live time and reports sanitized stale-write code',
    () async {
      final backend = GuardBackend();
      final guard = MonotonicAnchorStore.wrap(backend);
      TrueTimeEngine engine(int mono) => TrueTimeEngine(
        clock: FakeClock()..elapsed = Duration(seconds: mono),
        sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
        epochProvider: FakeEpochProvider(),
        store: guard,
        autoRefresh: false,
        foreground: false,
      );
      final newer = engine(20), older = engine(10);
      addTearDown(newer.dispose);
      addTearDown(older.dispose);
      expect((await newer.sync()).success, isTrue);
      final saved = Map.of(backend.record!);
      final events = <TimeEvent>[];
      older.events.listen(events.add);
      expect((await older.sync()).success, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(older.isTrusted, isTrue);
      expect(backend.record, saved);
      expect(
        events
            .where((e) => e.kind == TimeEventKind.storageFailed)
            .single
            .detail,
        startsWith('storageStaleWrite:'),
      );
    },
  );
  test('rejects an older comparable record already on disk', () async {
    final backend = GuardBackend()..record = record(20);
    final guard = MonotonicAnchorStore.wrap(backend);
    await expectLater(
      guard.save(record(10, sequence: AnchorRecord.maxSequence)),
      throwsA(stale),
    );
    expect(backend.record!['monoUs'], 20);
    expect(backend.writes, 0);
  });
  test(
    'two shared callers compare only after actual write completion',
    () async {
      final backend = GuardBackend()..block = Completer();
      final a = MonotonicAnchorStore.wrap(backend),
          b = MonotonicAnchorStore.wrap(backend);
      expect(a, same(b));
      final first = a.save(record(20));
      await backend.started.future;
      final second = expectLater(b.save(record(10)), throwsA(stale));
      backend.block!.complete();
      await first;
      await second;
      expect(backend.writes, 1);
      expect(backend.record!['monoUs'], 20);
    },
  );
  test(
    'equal monotonic values replace whole records, ignoring sequence rollover',
    () async {
      final backend = GuardBackend()
        ..record = record(20, sequence: AnchorRecord.maxSequence);
      await MonotonicAnchorStore.wrap(backend).save(record(20));
      expect(backend.record!['sequence'], 1);
    },
  );
  for (final changed in ['boot', 'scope', 'domain', 'policy', 'missingEpoch']) {
    test(
      '$changed is incomparable and requires exclusive namespace ownership',
      () async {
        final backend = GuardBackend()..record = record(20);
        final incoming = record(
          10,
          boot: changed == 'boot' ? 'new' : 'boot',
          scope: changed == 'scope' ? 'new' : 'scope',
          domain: changed == 'domain' ? 'new' : 'domain',
          policy: changed == 'policy' ? 'new' : 'policy',
          epoch: changed != 'missingEpoch',
        );
        await MonotonicAnchorStore.wrap(backend).save(incoming);
        expect(backend.record, incoming);
      },
    );
  }
  test(
    'read failure preserves stored value and does not start a write',
    () async {
      final backend = GuardBackend()
        ..record = record(20)
        ..fail = true;
      await expectLater(
        MonotonicAnchorStore.wrap(backend).save(record(30)),
        throwsStateError,
      );
      expect(backend.record!['monoUs'], 20);
      expect(backend.writes, 0);
    },
  );
  test(
    'invalid incoming and unsupported stored schema preserve disk',
    () async {
      final backend = GuardBackend()..record = (record(20)..['version'] = 3);
      final guard = MonotonicAnchorStore.wrap(backend);
      await expectLater(guard.save(record(30)), throwsFormatException);
      backend.record = record(20);
      await expectLater(
        guard.save(record(30)..['sources'] = []),
        throwsFormatException,
      );
      expect(backend.record!['monoUs'], 20);
      expect(backend.writes, 0);
    },
  );
  test(
    'caller timeout retains comparison lock until the backend settles',
    () async {
      final backend = GuardBackend()..block = Completer();
      final guard = MonotonicAnchorStore.wrap(backend);
      final first = guard.save(record(20));
      await backend.started.future;
      await expectLater(
        first.timeout(Duration.zero),
        throwsA(isA<TimeoutException>()),
      );
      final next = expectLater(guard.save(record(10)), throwsA(stale));
      backend.block!.complete();
      await first;
      await next;
      expect(backend.record!['monoUs'], 20);
    },
  );
}
