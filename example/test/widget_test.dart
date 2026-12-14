import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_true_time/flutter_true_time.dart';
import 'package:flutter_true_time_example/main.dart';

import '../integration_test/restart_test.dart'
    show FixtureSource, readQualificationSeed, SeedReadStatus;

class DemoSource implements TimeSource {
  const DemoSource(this.id, this.ready);
  @override
  final String id;
  final Future<void> ready;
  @override
  String get endpoint => id;
  @override
  String get providerGroup => id;
  @override
  String get configurationKey => id;
  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) async {
    await ready;
    return TimeSample(
      utc: DateTime.utc(2026, 11, 11),
      at: clock.snapshot(),
      uncertainty: const Duration(milliseconds: 50),
    );
  }
}

class DemoClock extends StopwatchClock {
  Duration elapsed = Duration.zero;

  @override
  ClockSnapshot snapshot() => ClockSnapshot(elapsed, 'demo');
}

void main() {
  test('restart sources agree after a scheduling delay', () async {
    final clock = DemoClock()..elapsed = const Duration(hours: 1);
    const timeout = Duration(seconds: 3);
    final a = await FixtureSource('a', false).query(clock, timeout);
    clock.elapsed += const Duration(milliseconds: 100);
    final b = await FixtureSource('b', false).query(clock, timeout);
    expect(b.utc.difference(a.utc), b.at.elapsed - a.at.elapsed);
    expect(b.uncertainty, const Duration(milliseconds: 10));
  });

  test('restart qualification distinguishes failed seed reads', () async {
    final empty = await readQualificationSeed(() async => null);
    final timeout = await readQualificationSeed(
      () => Completer<Map<String, Object?>?>().future,
      timeout: Duration.zero,
    );
    final unavailable = await readQualificationSeed(
      () async => throw StateError('private backend error'),
    );
    final malformed = await readQualificationSeed(() async => {'version': 2});
    expect(empty.status, SeedReadStatus.empty);
    expect(timeout.status, SeedReadStatus.timeout);
    expect(unavailable.status, SeedReadStatus.storageError);
    expect(malformed.status, SeedReadStatus.malformed);
  });
  testWidgets('demo distinguishes unavailable, ready and stale UTC', (
    tester,
  ) async {
    final allowSync = Completer<void>();
    final clock = DemoClock();
    await tester.pumpWidget(
      MaterialApp(
        home: ClockDemo(
          enablePersistence: false,
          clock: clock,
          sources: [
            DemoSource('a', allowSync.future),
            DemoSource('b', allowSync.future),
          ],
        ),
      ),
    );
    expect(find.text('UTC time unavailable'), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget);

    allowSync.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('2026-11-11T00:00:00.000Z'), findsOneWidget);
    expect(
      find.text(
        'Network-derived estimate. Not cryptographically authenticated.',
      ),
      findsOneWidget,
    );

    clock.elapsed = const Duration(hours: 25);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Stale estimate'), findsOneWidget);
    expect(find.text('2026-11-12T01:00:00.000Z'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
