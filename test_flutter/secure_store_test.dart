import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_true_time/flutter_true_time.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  for (final encoded in ['[]', 'null', '42', '"text"', '{invalid']) {
    test(
      'secure store classifies malformed object $encoded as corruption',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (_) async => encoded);
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );
        final store = SecureAnchorStore.open(
          PersistenceConfig(namespace: 'diagnostic.test'),
        );
        await expectLater(store.load(), throwsFormatException);
      },
    );
  }
}
