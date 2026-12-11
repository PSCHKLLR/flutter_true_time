import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_true_time/flutter_true_time.dart';

class LegacyStore implements SecureAnchorStore {
  LegacyStore(this.config);
  @override
  final PersistenceConfig config;
  @override
  Future<Map<String, Object?>?> load() async => null;
  @override
  Future<void> save(Map<String, Object?> record) async {}
}

class LegacyStoreWithMember extends LegacyStore {
  LegacyStoreWithMember(super.config);
  String recoverCorruptRecord() => 'application-owned';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    '3.0 store implementations need no additional instance members',
    () async {
      final store = LegacyStore(PersistenceConfig(namespace: 'legacy.store'));
      expect(await store.load(), isNull);
      expect(
        await store.recoverCorruptRecord(),
        AnchorRecoveryOutcome.unsupportedStore,
      );
    },
  );
  test(
    'an existing recovery-named member keeps its application-owned type',
    () {
      final store = LegacyStoreWithMember(
        PersistenceConfig(namespace: 'legacy.member'),
      );
      expect(store.recoverCorruptRecord(), 'application-owned');
    },
  );
}
