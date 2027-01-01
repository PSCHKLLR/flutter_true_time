import 'dart:async';
import 'package:flutter_true_time/core.dart';
import 'package:test/test.dart';
import 'helpers.dart';

void main() {
  late OneShotClock clock;
  late SwitchableWall wall;
  late FakeScheduler scheduler;
  late TrueTimeEngine engine;
  late List<TimeEvent> events;
  Iterable<String?> failures() => events
      .where((event) => event.kind == TimeEventKind.schedulingFailed)
      .map((event) => event.detail);

  setUp(() {
    clock = OneShotClock();
    wall = SwitchableWall();
    scheduler = FakeScheduler();
    engine = TrueTimeEngine(
      sources: [FakeSource('a', 'a'), FakeSource('b', 'b')],
      clock: clock,
      wallClock: wall,
      scheduler: scheduler,
      autoRefresh: false,
    );
    events = [];
    final subscription = engine.events.listen(events.add);
    addTearDown(subscription.cancel);
  });
  tearDown(() => engine.dispose());

  test(
    'initial sampling failure leaves shared initialization usable',
    () async {
      wall.onNextRead = () => clock.failNext = true;
      final first = engine.initialize();
      expect(engine.initialize(), same(first));
      await first;
      expect((await engine.forceResync()).success, isTrue);
      await engine.initialize();
      expect(
        (await engine.waitUntilReady()).availability,
        TimeAvailability.ready,
      );
      expect(failures(), ['Diagnostic poll sampling failed']);
      expect(wall.calls, 1);
      expect(scheduler.countAt(engine.diagnosticInterval), 1);
    },
  );

  test('resume starts sync despite diagnostic sampling failure', () async {
    await engine.initialize();
    await engine.forceResync();
    engine.suspend();
    wall.onNextRead = () => clock.failNext = true;
    engine.resume();
    expect(engine.status.syncInProgress, isTrue);
    expect((await engine.forceResync()).success, isTrue);
    expect(engine.isTrusted, isTrue);
    expect(failures(), ['Diagnostic poll sampling failed']);
    expect(scheduler.countAt(engine.diagnosticInterval), 1);
  });

  test(
    'scheduled sampling failure resets the baseline and retries once',
    () async {
      await engine.initialize();
      await engine.forceResync();
      final before = engine.now();
      // Drain asynchronous availability and sync events before the poll.
      await Future<void>.delayed(Duration.zero);
      events.clear();
      final poll = scheduler.callback!;
      wall.onNextRead = () => clock.failNext = true;
      final errors = await captureAsyncErrors(() async {
        scheduleMicrotask(poll);
      });
      expect(errors, isEmpty);
      expect(events.single.kind, TimeEventKind.schedulingFailed);
      expect(events.single.detail, 'Diagnostic poll sampling failed');
      expect(engine.status.lastError, isNull);
      expect(scheduler.delay, engine.diagnosticInterval);
      expect(scheduler.countAt(engine.diagnosticInterval), 1);
      poll(); // A duplicate delivery of the failed poll is obsolete.
      expect(wall.calls, 2);

      wall.utc = wall.utc.add(const Duration(days: 1));
      wall.zone = 'A';
      scheduler.callback!();
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));

      wall.utc = wall.utc.add(const Duration(days: 1));
      wall.zone = 'B';
      scheduler.callback!();
      await Future<void>.delayed(Duration.zero);
      expect(events.map((event) => event.kind), [
        TimeEventKind.schedulingFailed,
        TimeEventKind.wallClockChanged,
        TimeEventKind.timezoneChanged,
      ]);
      expect(engine.now(), before);
      final stale = scheduler.callback!;
      await engine.dispose();
      stale();
      expect(wall.calls, 4);
      expect(scheduler.callback, isNull);
    },
  );

  test('suspension during a failed poll prevents rearming', () async {
    await engine.initialize();
    await engine.forceResync();
    wall.onNextRead = () {
      engine.suspend();
      clock.failNext = true;
    };
    scheduler.callback!();
    expect(scheduler.callback, isNull);
  });

  test('recovery still detects a changed monotonic session', () async {
    await engine.initialize();
    await engine.forceResync();
    wall.onNextRead = () => clock.failNext = true;
    scheduler.callback!();
    final original = clock.session;
    clock.session = 'new-session';
    scheduler.callback!();
    // Restore the old ID so a later read cannot mask a missed invalidation.
    clock.session = original;
    expect(engine.estimate(), isNull);
  });

  test(
    'explicit polls and reads propagate the original sampling error',
    () async {
      await engine.sync();
      clock.failNext = true;
      expect(engine.pollDiagnostics, throwsA(same(clock.failure)));
      clock.failNext = true;
      expect(engine.read, throwsA(same(clock.failure)));
    },
  );

  test('failed initial diagnostic does not poison initialization', () async {
    wall.fail = true;
    await engine.initialize();
    await engine.initialize();
    expect((await engine.forceResync()).success, isTrue);
    expect(engine.isTrusted, isTrue);
    expect(wall.calls, 1);
    expect(scheduler.callback, isNotNull);
  });

  test('failed resume diagnostic preserves anchor and starts sync', () async {
    await engine.initialize();
    await engine.forceResync();
    final before = engine.now();
    engine.suspend();
    wall.fail = true;
    engine.resume();
    expect(engine.status.syncInProgress, isTrue);
    expect((await engine.forceResync()).success, isTrue);
    expect(engine.now(), before);
    expect(scheduler.callback, isNotNull);
  });

  test(
    'scheduled diagnostics retry after failure with a fresh baseline',
    () async {
      final kinds = events.map((event) => event.kind);
      await engine.initialize();
      await engine.forceResync();
      final before = engine.now();

      wall.fail = true;
      scheduler.callback!();
      expect(scheduler.delay, engine.diagnosticInterval);
      expect(engine.now(), before);
      expect(wall.calls, 2);

      // A failed read creates a gap; recovery starts a new diagnostic baseline.
      wall.fail = false;
      wall.utc = wall.utc.add(const Duration(days: 1));
      scheduler.callback!();
      await Future<void>.delayed(Duration.zero);
      expect(kinds, isNot(contains(TimeEventKind.wallClockChanged)));
      expect(wall.calls, 3);
      expect(scheduler.callback, isNotNull);

      wall.utc = wall.utc.add(const Duration(days: 1));
      scheduler.callback!();
      await Future<void>.delayed(Duration.zero);
      expect(kinds, contains(TimeEventKind.wallClockChanged));
      expect(engine.now(), before);

      engine.suspend();
      expect(scheduler.callback, isNull);
      engine.resume();
      await engine.forceResync();
      expect(scheduler.callback, isNotNull);
      await engine.dispose();
      expect(scheduler.callback, isNull);
    },
  );

  test('explicit failed poll does not throw or change trusted time', () async {
    await engine.sync();
    final before = engine.read();
    wall.fail = true;
    engine.pollDiagnostics();
    expect(engine.now(), before.utc);
    expect(engine.read().uncertainty, before.uncertainty);
  });

  test('polling after disposal still rejects misuse', () async {
    await engine.dispose();
    expect(
      engine.pollDiagnostics,
      throwsA(
        isA<TrueTimeException>().having((e) => e.code, 'code', 'disposed'),
      ),
    );
  });
}
