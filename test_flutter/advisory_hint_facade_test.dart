import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_true_time/flutter_true_time.dart';
import '../test/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(TrueTime.dispose);

  test(
    'facade exposes only an advisory hint while fresh synchronization waits',
    () async {
      final clock = FakeClock(), store = FakeStore();
      final seed = TrueTimeEngine(
        clock: clock,
        sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
        store: store,
        autoRefresh: false,
        foreground: false,
      );
      await seed.sync();
      await seed.dispose();
      final gate = Completer<void>();
      await TrueTime.initialize(
        clock: clock,
        store: store,
        sources: [
          FakeSource('a', 'a')..gate = gate,
          FakeSource('b', 'b')..gate = gate,
        ],
      );
      final hint = await TrueTime.loadAdvisoryHint();
      expect(hint, isNotNull);
      expect(TrueTime.isTrusted, isFalse);
      expect(TrueTime.estimate(), isNull);
      gate.complete();
      expect((await TrueTime.waitUntilReady()).restoredFromStorage, isFalse);
      expect(await TrueTime.loadAdvisoryHint(), isNull);
    },
  );
}
