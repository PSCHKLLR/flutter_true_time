import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_true_time/flutter_true_time.dart';
import '../test/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  var fixture = 0;
  late SecureAnchorStore store;
  late String key;
  late Map<String, String> values;
  late List<MethodCall> calls;
  Object? readError, deleteError;
  Completer<void>? readGate, deleteGate;
  late Completer<void> readStarted, deleteStarted;
  final valid = jsonEncode(
    AnchorRecord(
      utc: DateTime.utc(2026),
      monotonic: Duration.zero,
      uncertainty: Duration.zero,
      clockDomain: 'test',
      policyFingerprint: 'policy',
      sequence: 1,
      sourceIds: ['a'],
      providerGroups: ['a'],
    ).toMap(),
  );
  const corrupt = '{"version":2,"utcUs":"broken"}';

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final namespace = 'recovery.test.${fixture++}';
    store = SecureAnchorStore.open(PersistenceConfig(namespace: namespace));
    key = '$namespace.flutter_true_time.anchor.v2';
    values = {key: corrupt, 'unrelated': 'keep'};
    calls = [];
    readError = deleteError = null;
    readGate = deleteGate = null;
    readStarted = Completer();
    deleteStarted = Completer();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final args = call.arguments as Map;
          final target = args['key'] as String?;
          switch (call.method) {
            case 'read':
              if (!readStarted.isCompleted) readStarted.complete();
              if (readGate != null) await readGate!.future;
              if (readError != null) throw readError!;
              return values[target];
            case 'delete':
              if (!deleteStarted.isCompleted) deleteStarted.complete();
              if (deleteGate != null) await deleteGate!.future;
              if (deleteError != null) throw deleteError!;
              values.remove(target);
              return null;
            case 'write':
              values[target!] = args['value'] as String;
              return null;
            default:
              fail('Unexpected storage method ${call.method}');
          }
        });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'known v2 corruption permits exactly one scoped explicit delete',
    () async {
      expect(await store.recoverCorruptRecord(), AnchorRecoveryOutcome.removed);
      expect(values, {'unrelated': 'keep'});
      values[key] = corrupt;
      expect(
        await store.recoverCorruptRecord(),
        AnchorRecoveryOutcome.alreadyAttempted,
      );
      expect(calls.where((c) => c.method == 'delete'), hasLength(1));
      expect(calls.any((c) => c.method == 'deleteAll'), isFalse);
      expect(values[key], corrupt);
    },
  );

  for (final entry in <String, AnchorRecoveryOutcome>{
    '{"version":3}': AnchorRecoveryOutcome.schemaUnsupported,
    '{"version":1}': AnchorRecoveryOutcome.schemaUnsupported,
    '{"version":"2"}': AnchorRecoveryOutcome.unrecognizedFormat,
    '{invalid': AnchorRecoveryOutcome.unrecognizedFormat,
    '[]': AnchorRecoveryOutcome.unrecognizedFormat,
    'null': AnchorRecoveryOutcome.unrecognizedFormat,
  }.entries) {
    test(
      'preserves ${entry.key} without consuming the delete allowance',
      () async {
        values[key] = entry.key;
        expect(await store.recoverCorruptRecord(), entry.value);
        expect(values[key], entry.key);
        expect(calls.where((c) => c.method == 'delete'), isEmpty);
        values[key] = corrupt;
        expect(
          await store.recoverCorruptRecord(),
          AnchorRecoveryOutcome.removed,
        );
      },
    );
  }

  test('valid records and null reads do not authorize deletion', () async {
    values[key] = valid;
    expect(
      await store.recoverCorruptRecord(),
      AnchorRecoveryOutcome.validRecord,
    );
    expect(values[key], valid);
    values.remove(key);
    expect(
      await store.recoverCorruptRecord(),
      AnchorRecoveryOutcome.noReadableRecord,
    );
    expect(calls.where((c) => c.method == 'delete'), isEmpty);
  });

  for (final code in [
    'KeyringLocked',
    'StorageError',
    'Unexpected security result code',
    'timeout',
    'decryption failed',
  ]) {
    test(
      'native $code remains diagnostic-only and can recover after access returns',
      () async {
        readError = PlatformException(
          code: code,
          message: 'secret',
          details: 'private',
        );
        expect(
          await store.recoverCorruptRecord(),
          AnchorRecoveryOutcome.storageUnavailable,
        );
        expect(values[key], corrupt);
        expect(calls.where((c) => c.method == 'delete'), isEmpty);
        readError = null;
        values[key] = valid;
        expect(await store.load(), isNotNull);
        expect(
          await store.recoverCorruptRecord(),
          AnchorRecoveryOutcome.validRecord,
        );
      },
    );
  }

  test(
    'failed deletion is attempted once and preserves unrelated data',
    () async {
      deleteError = PlatformException(code: 'denied', message: 'secret');
      expect(
        await store.recoverCorruptRecord(),
        AnchorRecoveryOutcome.deleteFailed,
      );
      expect(
        await store.recoverCorruptRecord(),
        AnchorRecoveryOutcome.alreadyAttempted,
      );
      expect(values[key], corrupt);
      expect(values['unrelated'], 'keep');
      expect(calls.where((c) => c.method == 'delete'), hasLength(1));
    },
  );

  test(
    'a fresh write queued behind classification survives the deletion',
    () async {
      readGate = Completer();
      final recovery = store.recoverCorruptRecord();
      await readStarted.future;
      final write = store.save(jsonDecode(valid) as Map<String, dynamic>);
      expect(calls.any((c) => c.method == 'write'), isFalse);
      readGate!.complete();
      expect(await recovery, AnchorRecoveryOutcome.removed);
      await write;
      expect(values[key], valid);
      expect(await store.load(), isNotNull);
    },
  );

  test('a preceding fresh write is validated and never deleted', () async {
    await store.save(jsonDecode(valid) as Map<String, dynamic>);
    expect(
      await store.recoverCorruptRecord(),
      AnchorRecoveryOutcome.validRecord,
    );
    expect(values[key], valid);
    expect(calls.any((c) => c.method == 'delete'), isFalse);
  });

  test(
    'caller timeout retains delete ownership until actual completion',
    () async {
      deleteGate = Completer();
      final recovery = store.recoverCorruptRecord();
      await deleteStarted.future;
      await expectLater(
        recovery.timeout(Duration.zero),
        throwsA(isA<TimeoutException>()),
      );
      final write = store.save(jsonDecode(valid) as Map<String, dynamic>);
      expect(calls.any((c) => c.method == 'write'), isFalse);
      deleteGate!.complete();
      expect(await recovery, AnchorRecoveryOutcome.removed);
      await write;
      expect(values[key], valid);
    },
  );

  test(
    'fresh readiness does not wait for a blocked explicit recovery',
    () async {
      readGate = Completer();
      final recovery = store.recoverCorruptRecord();
      await readStarted.future;
      final engine = TrueTimeEngine(
        clock: FakeClock(),
        sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
        store: store,
        foreground: false,
        autoRefresh: false,
      );
      addTearDown(engine.dispose);
      final synchronization = engine.sync();
      expect((await engine.waitUntilReady()).restoredFromStorage, isFalse);
      expect(engine.isTrusted, isTrue);
      expect(values[key], corrupt);
      readGate!.complete();
      expect(await recovery, AnchorRecoveryOutcome.removed);
      expect((await synchronization).success, isTrue);
      expect(await store.load(), isNotNull);
      expect(values['unrelated'], 'keep');
    },
  );

  test(
    'Android read/write/delete all disable broad reset and algorithm migration',
    () async {
      await store.recoverCorruptRecord();
      await store.save(jsonDecode(valid) as Map<String, dynamic>);
      await store.load();
      for (final call in calls) {
        final options = (call.arguments as Map)['options'] as Map;
        expect(options['resetOnError'], 'false');
        expect(options['migrateOnAlgorithmChange'], 'false');
      }
    },
  );
}
