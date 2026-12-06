import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_true_time/flutter_true_time.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native UTC advances across a virtual lifecycle transition', (
    tester,
  ) async {
    const scenario = String.fromEnvironment('TRUE_TIME_LIFECYCLE_SCENARIO');
    final expected = {
      'android-sleep-idle': (
        TargetPlatform.android,
        'android.clock_boottime.us.v1',
      ),
      'ios-background': (TargetPlatform.iOS, 'darwin.mach_continuous.us.v1'),
    }[scenario];
    expect(
      expected,
      isNotNull,
      reason: 'Select a documented lifecycle scenario',
    );
    expect(kIsWeb, isFalse);
    expect(defaultTargetPlatform, expected!.$1);
    final clock = createPlatformClock();
    expect(clock.capabilities.domain, expected.$2);
    expect(clock.includesSleep, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      final a = _LifecycleSource('fixture-a');
      final b = _LifecycleSource('fixture-b');
      try {
        await TrueTime.initialize(clock: clock, sources: [a, b]);
        await TrueTime.waitUntilReady();
        // A resumed sync must not replace the anchor under test.
        a.online = b.online = false;
        expect(binding.lifecycleState, AppLifecycleState.resumed);

        DateTime? pausedAt;
        final resumedDwell = Completer<Duration>();
        final listener = AppLifecycleListener(
          onPause: () => pausedAt ??= DateTime.timestamp(),
          onResume: () {
            final paused = pausedAt;
            if (paused != null && !resumedDwell.isCompleted) {
              resumedDwell.complete(DateTime.timestamp().difference(paused));
            }
          },
        );
        try {
          final before = _capture();
          debugPrintSynchronously(
            'NATIVE_LIFECYCLE_READY $scenario '
            'utc=${before.reading.utc.toIso8601String()} '
            'uncertaintyUs=${before.reading.uncertainty.inMicroseconds}',
          );
          final dwell = await resumedDwell.future.timeout(
            const Duration(minutes: 2),
          );
          final after = _capture();

          final utcAdvance = after.reading.utc.difference(before.reading.utc);
          final bound = before.reading.uncertainty + after.reading.uncertainty;
          final referenceLow = after.wallBefore.difference(before.wallAfter);
          final referenceHigh = after.wallAfter.difference(before.wallBefore);

          binding.reportData = {
            'scenario': scenario,
            'clockDomain': clock.capabilities.domain,
            'utcBefore': before.reading.utc.toIso8601String(),
            'utcAfter': after.reading.utc.toIso8601String(),
            'uncertaintyBeforeUs': before.reading.uncertainty.inMicroseconds,
            'uncertaintyAfterUs': after.reading.uncertainty.inMicroseconds,
            'pausedToResumedUs': dwell.inMicroseconds,
            'utcAdvanceUs': utcAdvance.inMicroseconds,
            'referenceLowerUs': referenceLow.inMicroseconds,
            'referenceUpperUs': referenceHigh.inMicroseconds,
            'advanceUncertaintyUs': bound.inMicroseconds,
          };
          debugPrintSynchronously(
            'NATIVE_LIFECYCLE_REPORT ${jsonEncode(binding.reportData)}',
          );

          expect(dwell, greaterThanOrEqualTo(const Duration(seconds: 5)));
          expect(before.reading.availability, TimeAvailability.ready);
          expect(after.reading.availability, TimeAvailability.ready);
          expect(referenceLow, greaterThanOrEqualTo(utcAdvance - bound));
          expect(referenceHigh, lessThanOrEqualTo(utcAdvance + bound));
        } finally {
          listener.dispose();
        }
      } finally {
        await TrueTime.dispose();
      }
    });
  });
}

({DateTime wallBefore, TimeReading reading, DateTime wallAfter}) _capture() {
  // The wall clock is an independent elapsed-time reference for this test.
  // Bracketing each read accounts for the reference's sampling delay.
  final wallBefore = DateTime.timestamp();
  final reading = TrueTime.read();
  final wallAfter = DateTime.timestamp();
  expect(wallAfter.isBefore(wallBefore), isFalse);
  return (wallBefore: wallBefore, reading: reading, wallAfter: wallAfter);
}

class _LifecycleSource implements TimeSource {
  _LifecycleSource(this.id);

  @override
  final String id;
  bool online = true;

  @override
  String get endpoint => id;
  @override
  String get providerGroup => id;
  @override
  String get configurationKey => 'native-lifecycle-fixture:$id:v1';

  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) async {
    cancellation?.throwIfCancelled();
    if (!online) throw StateError('Deliberate offline lifecycle phase');
    final at = clock.snapshot();
    return TimeSample(
      utc: DateTime.utc(2026, 11, 12).add(at.elapsed),
      at: at,
      uncertainty: const Duration(milliseconds: 10),
    );
  }
}
