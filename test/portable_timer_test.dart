import 'dart:async';
import 'package:flutter_true_time/core.dart';
import 'package:flutter_true_time/src/portable_timer.dart';
import 'package:test/test.dart';
import 'helpers.dart';

class _Wall implements WallClockReader {
  int calls = 0;
  @override
  WallClockSample read() {
    calls++;
    return WallClockSample(DateTime.utc(2026), Duration.zero, 'UTC');
  }
}

void main() {
  const long = Duration(days: 30);
  test('checkpoints count late delivery, finish once and cancel', () {
    var elapsed = Duration.zero;
    var calls = 0;
    late Duration next;
    late void Function() fire;
    late Timer active;
    runZoned(
      () {
        final timer = PortableTimer(
          const Duration(days: 50),
          () => calls++,
          elapsed: () => elapsed,
        );
        expect(next, const Duration(days: 20));
        elapsed = const Duration(days: 21);
        fire();
        expect(next, const Duration(days: 20));
        elapsed = const Duration(days: 43);
        fire();
        expect(next, const Duration(days: 7));
        expect(calls, 0);
        elapsed = const Duration(days: 50);
        fire();
        fire();
        expect(calls, 1);
        timer.cancel();
        elapsed = Duration.zero;
        final cancelled = PortableTimer(
          long,
          () => calls++,
          elapsed: () => elapsed,
        );
        elapsed = const Duration(days: 20);
        fire();
        expect(next, const Duration(days: 10));
        cancelled.cancel();
        expect(active.isActive, isFalse);
        elapsed = long;
        fire();
        expect(calls, 1);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, delay, callback) {
          next = delay;
          active = parent.createTimer(zone, delay, callback);
          fire = () {
            active.cancel();
            zone.run(callback);
          };
          return active;
        },
      ),
    );
  });

  test('disposal cancels long maintenance and source deadlines', () async {
    final pending = <Timer>[];
    await runZoned(
      () async {
        final gate = Completer<void>();
        final a = FakeSource('a', 'a')..gate = gate;
        final engine = TrueTimeEngine(
          clock: FakeClock(),
          sources: [a, FakeSource('b', 'b')],
          config: const TrueTimeConfig(
            refreshInterval: long,
            syncDeadline: long,
            sourceTimeout: long,
          ),
          wallClock: _Wall(),
          diagnosticInterval: long,
        );
        addTearDown(engine.dispose);
        await engine.initialize();
        final ready = engine.waitUntilReady(timeout: long);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        gate.complete();
        await ready;
        await Future<void>.delayed(Duration.zero);
        expect(pending.where((timer) => timer.isActive), hasLength(2));
        await engine.dispose();
        expect(pending.any((timer) => timer.isActive), isFalse);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, delay, callback) {
          final timer = parent.createTimer(zone, delay, callback);
          if (delay >= const Duration(days: 20)) pending.add(timer);
          return timer;
        },
      ),
    );
  });

  test('30-day refresh and diagnostics do not fire immediately', () async {
    final wall = _Wall();
    final source = FakeSource('a', 'a');
    final engine = TrueTimeEngine(
      sources: [source, FakeSource('b', 'b')],
      clock: FakeClock(),
      wallClock: wall,
      diagnosticInterval: long,
      config: const TrueTimeConfig(refreshInterval: long),
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    await engine.waitUntilReady();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(source.calls, 1);
    expect(wall.calls, 1);
  });
}
