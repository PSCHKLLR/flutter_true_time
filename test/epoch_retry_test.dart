import 'dart:async';

import 'package:flutter_true_time/core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

class _ControlledEpoch implements BootEpochProvider {
  final attempts = <Completer<BootEpoch?>>[];

  @override
  Future<BootEpoch?> currentEpoch(ClockCapabilities clock) {
    final attempt = Completer<BootEpoch?>();
    attempts.add(attempt);
    return attempt.future;
  }
}

void main() {
  late FakeClock clock;
  late FakeStore store;
  late _ControlledEpoch provider;

  setUp(() {
    clock = FakeClock();
    store = FakeStore();
    provider = _ControlledEpoch();
  });

  TrueTimeEngine engine({Duration timeout = const Duration(seconds: 3)}) {
    final current = TrueTimeEngine(
      clock: clock,
      sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
      store: store,
      epochProvider: provider,
      config: TrueTimeConfig(sourceTimeout: timeout),
      autoRefresh: false,
    );
    addTearDown(current.dispose);
    return current;
  }

  BootEpoch epoch(String id) => BootEpoch(
    id: id,
    installationScope: 'fixture',
    clockDomain: clock.domain,
  );

  for (final failedWithError in [false, true]) {
    test(
      'explicit retry recovers epoch after unavailable result: error=$failedWithError',
      () async {
        final current = engine();
        final initial = current.sync();
        if (failedWithError) {
          provider.attempts.single.completeError(StateError('unavailable'));
        } else {
          provider.attempts.single.complete(null);
        }
        expect((await initial).success, isTrue);
        final oldReading = current.read();
        expect(AnchorRecord.fromMap(store.record!).epoch, isNull);
        expect((await current.sync()).success, isTrue);
        final oldRecord = store.record;
        expect(provider.attempts, hasLength(1));

        final first = current.retryBootEpoch();
        final second = current.retryBootEpoch();
        expect(provider.attempts, hasLength(2));
        expect(current.now(), oldReading.utc);
        provider.attempts.last.complete(epoch('recovered'));
        expect(await Future.wait([first, second]), [true, true]);
        expect(store.record, same(oldRecord));
        expect(await current.retryBootEpoch(), isTrue);
        expect(provider.attempts, hasLength(2));
        expect((await current.sync()).success, isTrue);
        expect(AnchorRecord.fromMap(store.record!).epoch?.id, 'recovered');
      },
    );
  }

  test('a timed-out attempt cannot replace newer verified evidence', () async {
    final current = engine(timeout: const Duration(milliseconds: 50));
    expect(await current.retryBootEpoch(), isFalse);
    final next = current.retryBootEpoch();
    provider.attempts.last.complete(epoch('new'));
    expect(await next, isTrue);
    provider.attempts.first.complete(epoch('late'));
    expect((await current.sync()).success, isTrue);
    expect(AnchorRecord.fromMap(store.record!).epoch?.id, 'new');
  });

  test('generation change and disposal invalidate pending retries', () async {
    final current = engine();
    final obsolete = current.retryBootEpoch();
    current.invalidateContinuity();
    final replacement = current.retryBootEpoch();
    provider.attempts.first.complete(epoch('previous generation'));
    expect(await obsolete, isFalse);
    await current.dispose();
    expect(await replacement, isFalse);
    provider.attempts.last.complete(epoch('disposed'));
  });
}
