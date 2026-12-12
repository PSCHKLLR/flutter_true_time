import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutter_true_time/flutter_true_time.dart';

// This deterministic fixture tests native persistence/epoch proof, not providers.
class FixtureSource implements TimeSource {
  FixtureSource(this.id, this.offline);
  @override
  final String id;
  final bool offline;
  @override
  String get endpoint => id;
  @override
  String get providerGroup => id;
  @override
  String get configurationKey => 'native-restart-fixture:$id:v1';
  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    if (offline) throw StateError('Deliberate offline qualification phase');
    final at = clock.snapshot();
    return TimeSample(
      // Pair both fixtures with the same synthetic UTC at monotonic zero.
      // A delay between queries must not shift their projected intervals.
      utc: DateTime.utc(2026, 11, 12).add(at.elapsed),
      at: at,
      uncertainty: const Duration(milliseconds: 10),
    );
  }
}

enum SeedReadStatus { empty, timeout, storageError, malformed, readable }

Future<({SeedReadStatus status, AnchorRecord? record})> readQualificationSeed(
  Future<Map<String, Object?>?> Function() load, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  try {
    final stored = await load().timeout(timeout);
    if (stored == null) return (status: SeedReadStatus.empty, record: null);
    return (
      status: SeedReadStatus.readable,
      record: AnchorRecord.fromMap(stored),
    );
  } on TimeoutException {
    return (status: SeedReadStatus.timeout, record: null);
  } on FormatException {
    return (status: SeedReadStatus.malformed, record: null);
  } on TypeError {
    return (status: SeedReadStatus.malformed, record: null);
  } on ArgumentError {
    return (status: SeedReadStatus.malformed, record: null);
  } catch (_) {
    return (status: SeedReadStatus.storageError, record: null);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native restart qualification phase', (tester) async {
    const phase = String.fromEnvironment(
      'TRUE_TIME_RESTART_PHASE',
      defaultValue: 'seed',
    );
    const runId = String.fromEnvironment('TRUE_TIME_RESTART_RUN_ID');
    const unreadableBackup = bool.fromEnvironment(
      'TRUE_TIME_BACKUP_UNREADABLE',
    );
    expect(
      RegExp(r'^[a-zA-Z0-9_-]{8,64}$').hasMatch(runId),
      isTrue,
      reason: 'Use one fresh run ID for all phases of a qualification run',
    );
    expect([
      'seed',
      'same-boot',
      'changed-boot',
      'backup-restore',
      'unavailable-storage',
    ], contains(phase));
    final config = PersistenceConfig(
      namespace: 'dev.pschkllr.flutter_true_time.qualification.$runId',
    );
    final clock = createPlatformClock(),
        epoch = createPlatformEpochProvider(config);
    final store = SecureAnchorStore.open(config);
    final expectsBootProof =
        !kIsWeb &&
        [
          TargetPlatform.android,
          TargetPlatform.linux,
        ].contains(defaultTargetPlatform);
    final engine = TrueTimeEngine(
      sources: [
        FixtureSource('fixture-a', phase != 'seed'),
        FixtureSource('fixture-b', phase != 'seed'),
      ],
      clock: clock,
      store: store,
      epochProvider: epoch,
      autoRefresh: false,
    );
    addTearDown(engine.dispose);
    Future<({SeedReadStatus status, AnchorRecord? record})> readSeed() async {
      final result = await readQualificationSeed(store.load);
      debugPrint(
        'Restart qualification: phase=$phase seed=${result.status.name}',
      );
      return result;
    }

    await tester.runAsync(() async {
      final proof = await epoch.currentEpoch(clock.capabilities);
      expect(proof?.isValid ?? false, expectsBootProof);
      if (phase == 'seed') {
        expect((await readSeed()).status, SeedReadStatus.empty);
        final start = clock.snapshot().elapsed;
        final result = await engine.sync();
        expect(
          result.success,
          isTrue,
          reason: 'Seed sync failed: ${result.error?.code}',
        );
        final seed = await readSeed();
        expect(seed.status, SeedReadStatus.readable);
        final record = seed.record!;
        expect(record.epoch == proof, isTrue);
        expect(record.monotonic, greaterThanOrEqualTo(start));
        expect(record.monotonic, lessThanOrEqualTo(clock.snapshot().elapsed));
        debugPrint(
          'Seed elapsed microseconds: ${record.monotonic.inMicroseconds}',
        );
        return;
      }

      if (phase == 'changed-boot') expect(expectsBootProof, isTrue);
      if (phase == 'backup-restore') {
        expect(
          !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
          isTrue,
        );
      }
      final seed = await readSeed();
      if (phase == 'unavailable-storage') {
        expect(
          seed.status,
          anyOf(SeedReadStatus.timeout, SeedReadStatus.storageError),
          reason: 'Storage must actually fail',
        );
      } else if (phase == 'backup-restore' && unreadableBackup) {
        expect(
          seed.status,
          anyOf(
            SeedReadStatus.empty,
            SeedReadStatus.timeout,
            SeedReadStatus.storageError,
          ),
          reason: 'Expected the backup seed to be unreadable',
        );
      } else {
        expect(seed.status, SeedReadStatus.readable);
        final saved = seed.record!;
        if (phase == 'same-boot') {
          expect(saved.epoch == proof, isTrue);
        } else {
          final previous = saved.epoch;
          expect(previous?.isValid, isTrue);
          if (phase == 'changed-boot') {
            expect(
              previous!.installationScope == proof!.installationScope,
              isTrue,
            );
            expect(previous.id != proof.id, isTrue);
            final elapsed = clock.snapshot().elapsed;
            expect(elapsed, greaterThan(saved.monotonic));
            debugPrint(
              'Restart qualification: installation scope matched, boot epoch '
              'changed, elapsed microseconds: ${elapsed.inMicroseconds}',
            );
          } else {
            expect(
              previous!.installationScope != proof!.installationScope,
              isTrue,
            );
          }
        }
      }
      final events = <TimeEventKind>[];
      final subscription = engine.events.listen(
        (event) => events.add(event.kind),
      );
      try {
        await engine.initialize();
        expect((await engine.sync()).success, isFalse);
        final shouldRestore = phase == 'same-boot' && expectsBootProof;
        if (shouldRestore) {
          expect(engine.read().restoredFromStorage, isTrue);
          expect(engine.now().isUtc, isTrue);
          debugPrint('Restart qualification: same-boot offline restore passed');
        } else {
          expect(engine.estimate(), isNull);
          expect(engine.now, throwsA(isA<TrueTimeException>()));
          debugPrint(
            'Restart qualification: phase=$phase offline engine unavailable',
          );
        }
        if (phase == 'unavailable-storage') {
          expect(events, contains(TimeEventKind.storageFailed));
        }
        if (phase == 'changed-boot') {
          expect(events, isNot(contains(TimeEventKind.storageFailed)));
          expect(events, isNot(contains(TimeEventKind.restored)));
        }
      } finally {
        await subscription.cancel();
      }
    });
  });
}
