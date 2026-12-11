import 'package:flutter_true_time/core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

// Generated offline by v3.0.0 (982743e8675d8fb10da77a067a0d9e58e41f943d)
// using the same synthetic helpers/configuration, not the current encoder.
const publishedAnchor = <String, Object?>{
  'version': 2,
  'utcUs': 1794355200000000,
  'monoUs': 0,
  'uncertaintyUs': 10000,
  'clockDomain': 'test.boottime.v1',
  // Published VM and JS encoders differ in integral-double JSON encoding.
  'policy': bool.fromEnvironment('dart.library.js_interop')
      ? '2a24506519707a9a579281965683d184f87e9a8412dcaa8abba0f2e445d69964'
      : 'a6af0a59e126ee344260c0b6edcf5164601d9b9bc52e657cfc525190f09ff886',
  'sequence': 1,
  'sources': ['a', 'b'],
  'groups': ['a', 'b'],
  'epoch': {
    'id': 'boot-1',
    'scope': 'installation-1',
    'domain': 'test.boottime.v1',
  },
};

// This exhaustive expression compiled against 3.0.0 and must keep compiling.
int legacyEventCode(TimeEventKind kind) => switch (kind) {
  TimeEventKind.synchronized => 0,
  TimeEventKind.restored => 1,
  TimeEventKind.availabilityChanged => 2,
  TimeEventKind.syncFailed => 3,
  TimeEventKind.continuityLost => 4,
  TimeEventKind.storageFailed => 5,
  TimeEventKind.persistenceUnavailable => 6,
  TimeEventKind.wallClockChanged => 7,
  TimeEventKind.timezoneChanged => 8,
  TimeEventKind.schedulingFailed => 9,
};

class LegacyEvent implements TimeEvent {
  const LegacyEvent(this.kind, [this.detail]);
  @override
  final TimeEventKind kind;
  @override
  final String? detail;
}

class LegacyEngine extends TrueTimeEngine {
  LegacyEngine()
    : super(sources: const [], foreground: false, autoRefresh: false);
  // Applications could already own this member name before 3.1.0.
  String loadAdvisoryHint() => 'application-owned';
}

class ExternalEngine implements TrueTimeEngine {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('External implementation has no built-in private state');
}

void main() {
  test(
    '3.0 exhaustive event switches and event implementations remain valid',
    () {
      expect(
        TimeEventKind.values.map(legacyEventCode),
        List.generate(10, (i) => i),
      );
      const TimeEvent Function(TimeEventKind, [String?]) constructor =
          TimeEvent.new;
      expect(constructor(TimeEventKind.restored).detail, isNull);
      const implemented = LegacyEvent(TimeEventKind.storageFailed, 'message');
      expect(legacyEventCode(implemented.kind), 5);
    },
  );
  test('an existing engine subclass member keeps its original type', () async {
    final engine = LegacyEngine();
    expect(engine.loadAdvisoryHint(), 'application-owned');
    await engine.dispose();
  });
  test(
    'optional extensions do not invoke foreign engine private state',
    () async {
      final external = ExternalEngine();
      expect(await external.loadAdvisoryHint(), isNull);
      expect(await external.restoreRejections.toList(), isEmpty);
    },
  );
  test(
    'a real 3.0 record restores and subsequent saves keep its policy',
    () async {
      final store = FakeStore()..record = Map.of(publishedAnchor);
      final engine = TrueTimeEngine(
        clock: FakeClock(),
        sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
        store: store,
        epochProvider: FakeEpochProvider(),
        foreground: false,
        autoRefresh: false,
      );
      addTearDown(engine.dispose);
      final rejections = <RestoreRejectionReason>[];
      engine.restoreRejections.listen(rejections.add);
      await engine.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(rejections, isEmpty);
      expect(engine.read().restoredFromStorage, isTrue);
      expect(engine.now().microsecondsSinceEpoch, publishedAnchor['utcUs']);
      expect((await engine.sync()).success, isTrue);
      expect(store.record!['sequence'], 2);
      expect(store.record!['policy'], publishedAnchor['policy']);
    },
  );
}
