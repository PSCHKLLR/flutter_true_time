import 'dart:async';
import 'dart:convert';
import 'package:test/test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_true_time/core.dart';
import 'helpers.dart';

http.Client _validDateClient() => MockClient(
  (_) async => http.Response(
    '',
    200,
    headers: {
      'date': 'Wed, 11 Nov 2026 00:00:00 GMT',
      'cache-control': 'no-store',
      'age': '0',
    },
  ),
);

// Keep the built-in ID, endpoint and policy key. Replace only transport.
class _OfflineNtpSource extends NtpSource {
  const _OfflineNtpSource(
    super.host, {
    super.port,
    super.providerGroup = 'one',
  });

  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) => FakeSource(
    id,
    providerGroup,
  ).query(clock, timeout, cancellation: cancellation);
}

class _LegacyHttpsDateSource extends HttpsDateSource {
  _LegacyHttpsDateSource(super.url)
    : super(
        providerGroup: 'example',
        clientFactory: _validDateClient,
        configurationIdentity: 'fixture',
      );

  @override
  String get id => 'https:$url';

  @override
  String get configurationKey =>
      jsonEncode(['https-date', url.toString(), providerGroup, 'fixture']);
}

void main() {
  group('NTP source identity', () {
    const mixed = _OfflineNtpSource('Time.Example');
    const lower = _OfflineNtpSource('time.example');
    late FakeStore store;
    late FakeEpochProvider epoch;
    var process = 0;

    TrueTimeEngine engine(TimeSource source) {
      final result = TrueTimeEngine(
        sources: [source, FakeSource('other', 'two')],
        clock: FakeClock()..session = 'process-${++process}',
        store: store,
        epochProvider: epoch,
        foreground: false,
        autoRefresh: false,
      );
      addTearDown(result.dispose);
      return result;
    }

    Future<TrueTimeEngine> expectRejected(
      TimeSource source,
      RestoreRejectionReason reason,
    ) async {
      final restarted = engine(source);
      final rejections = <RestoreRejectionReason>[];
      restarted.restoreRejections.listen(rejections.add);
      await restarted.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(restarted.estimate(), isNull);
      expect(rejections, [reason]);
      return restarted;
    }

    setUp(() async {
      store = FakeStore();
      epoch = FakeEpochProvider();
      final writer = engine(mixed);
      expect((await writer.sync()).success, isTrue);
      expect(writer.read().sourceIds, contains('ntp:Time.Example:123'));
      await writer.dispose();
    });

    test(
      'a case edit requires fresh evidence before offline restore',
      () async {
        final same = engine(mixed);
        await same.initialize();
        expect(same.read().restoredFromStorage, isTrue);
        await same.dispose();

        final changed = await expectRejected(
          lower,
          RestoreRejectionReason.evidenceMismatch,
        );
        expect((await changed.sync()).success, isTrue);
        await changed.dispose();

        final restarted = engine(lower);
        await restarted.initialize();
        expect(restarted.read().restoredFromStorage, isTrue);
        expect(restarted.read().sourceIds, contains('ntp:time.example:123'));
      },
    );

    test('a different port changes the policy', () async {
      await expectRejected(
        const _OfflineNtpSource('Time.Example', port: 124),
        RestoreRejectionReason.policyChanged,
      );
    });

    test('a different provider changes the policy', () async {
      await expectRejected(
        const _OfflineNtpSource('Time.Example', providerGroup: 'new'),
        RestoreRejectionReason.policyChanged,
      );
    });

    test('the same hostname cannot restore across a reboot', () async {
      epoch.boot = 'boot-2';
      await expectRejected(mixed, RestoreRejectionReason.epochMismatch);
    });
  });

  test('case variants of one NTP endpoint cannot vote twice', () {
    expect(
      () => TrueTimeEngine(
        clock: FakeClock(),
        sources: const [
          NtpSource('Time.Example', providerGroup: 'one'),
          NtpSource('time.example', providerGroup: 'two'),
        ],
      ),
      throwsArgumentError,
    );
  });

  final url = Uri.parse('https://clock.example/time');
  final privateUrl = Uri.parse(
    'https://clock.example/private-path?token=fixture',
  );

  test(
    'HTTPS IDs are stable and policy still binds the full configured URI',
    () {
      final original = HttpsDateSource(privateUrl, providerGroup: 'example');
      final rotated = HttpsDateSource(
        privateUrl.replace(query: 'token=rotated'),
        providerGroup: 'example',
      );
      expect(original.id, matches(r'^https:[a-f0-9]{64}$'));
      expect(rotated.id, original.id);
      expect(rotated.endpoint, original.endpoint);
      expect(rotated.configurationKey, isNot(original.configurationKey));
      expect(original.configurationKey, isNot(contains('private-path')));
      expect(
        HttpsDateSource(
          Uri.parse('https://other.example/time'),
          providerGroup: 'other',
        ).id,
        isNot(original.id),
      );
    },
  );

  for (final failDuringFactory in [true, false]) {
    test(
      'HTTPS transport diagnostics omit URI (factory: $failDuringFactory)',
      () async {
        final source = HttpsDateSource(
          privateUrl,
          providerGroup: 'example',
          clientFactory: () {
            if (failDuringFactory) throw StateError(privateUrl.toString());
            return MockClient(
              (request) async => throw http.ClientException(
                request.url.toString(),
                request.url,
              ),
            );
          },
        );
        final engine = TrueTimeEngine(
          sources: [source, FakeSource('b', 'b')],
          clock: FakeClock(),
          autoRefresh: false,
        );
        addTearDown(engine.dispose);
        final events = <TimeEvent>[];
        final subscription = engine.events.listen(events.add);
        addTearDown(subscription.cancel);
        final outcome = await engine.sync();
        expect(outcome.success, isFalse);
        expect(outcome.failures, {source.id: contains('httpTransport')});
        expect(outcome.failures.toString(), isNot(contains('private-path')));
        expect(
          events.map((event) => event.detail).join(),
          isNot(contains('token=')),
        );
      },
    );
  }

  test(
    'legacy HTTPS anchor requires fresh sync and new evidence restores',
    () async {
      final clock = FakeClock();
      final store = FakeStore();
      TrueTimeEngine makeEngine(TimeSource source) => TrueTimeEngine(
        sources: [source, FakeSource('b', 'b')],
        clock: clock,
        store: store,
        epochProvider: FakeEpochProvider(),
        foreground: false,
        autoRefresh: false,
      );
      HttpsDateSource currentSource() => HttpsDateSource(
        privateUrl,
        providerGroup: 'example',
        clientFactory: _validDateClient,
        configurationIdentity: 'fixture',
      );

      final legacy = makeEngine(_LegacyHttpsDateSource(privateUrl));
      addTearDown(legacy.dispose);
      expect((await legacy.sync()).success, isTrue);
      expect(legacy.read().sourceIds.join(), contains('private-path'));
      await legacy.dispose();

      clock.session = 'upgraded';
      final source = currentSource();
      final upgraded = makeEngine(source);
      addTearDown(upgraded.dispose);
      await upgraded.initialize();
      expect(upgraded.estimate(), isNull);
      expect((await upgraded.sync()).success, isTrue);
      expect(upgraded.read().sourceIds, contains(source.id));
      expect(jsonEncode(store.record), isNot(contains('private-path')));
      expect(jsonEncode(store.record), isNot(contains('token=')));
      await upgraded.dispose();

      clock.session = 'restarted';
      final restarted = makeEngine(currentSource());
      addTearDown(restarted.dispose);
      await restarted.initialize();
      expect(restarted.read().restoredFromStorage, isTrue);
      expect(restarted.read().sourceIds, contains(source.id));
    },
  );

  test('HTTPS Date produces a UTC sample with coarse uncertainty', () async {
    final source = HttpsDateSource(
      url,
      providerGroup: 'example',
      clientFactory: () => MockClient((request) async {
        expect(request.method, 'HEAD');
        expect(request.followRedirects, isFalse);
        return http.Response(
          '',
          200,
          headers: {
            'date': 'Wed, 11 Nov 2026 00:00:00 GMT',
            'cache-control': 'no-store',
            'age': '0',
          },
        );
      }),
    );
    final sample = await source.query(FakeClock(), const Duration(seconds: 1));
    expect(sample.utc, DateTime.utc(2026, 11, 11));
    expect(sample.uncertainty, const Duration(seconds: 1));
  });
  for (final headers in <Map<String, String>>[
    {'date': 'Wed, 11 Nov 2026 00:00:00 GMT'},
    {
      'date': 'Wed, 11 Nov 2026 00:00:00 GMT',
      'cache-control': 'no-store',
      'age': '42',
    },
    {'cache-control': 'no-store'},
    {'date': 'Wed, 31 Feb 2026 00:00:00 GMT', 'cache-control': 'no-store'},
  ]) {
    test('HTTPS excludes absent or cached time evidence $headers', () async {
      final source = HttpsDateSource(
        url,
        providerGroup: 'example',
        clientFactory: () =>
            MockClient((_) async => http.Response('', 200, headers: headers)),
      );
      await expectLater(
        source.query(FakeClock(), const Duration(seconds: 1)),
        throwsA(isA<TrueTimeException>()),
      );
    });
  }
  test(
    'HTTPS absence of Age is rejected only for cross-origin browser queries',
    () async {
      final source = HttpsDateSource(
        url,
        providerGroup: 'example',
        clientFactory: () => MockClient(
          (_) async => http.Response(
            '',
            200,
            headers: {
              'date': 'Wed, 11 Nov 2026 00:00:00 GMT',
              'cache-control': 'no-store',
            },
          ),
        ),
      );
      final query = source.query(FakeClock(), const Duration(seconds: 1));
      if (const bool.fromEnvironment('dart.library.js_interop')) {
        await expectLater(
          query,
          throwsA(
            isA<TrueTimeException>()
                .having((error) => error.code, 'code', 'cachedResponse')
                .having(
                  (error) => error.toString(),
                  'reason',
                  contains('visible Age: 0'),
                ),
          ),
        );
      } else {
        expect((await query).utc, DateTime.utc(2026, 11, 11));
      }
    },
  );

  test('HTTPS redirects and insecure URLs are rejected', () async {
    expect(
      () =>
          HttpsDateSource(Uri.parse('http://example.com'), providerGroup: 'x'),
      throwsArgumentError,
    );
    final source = HttpsDateSource(
      url,
      providerGroup: 'x',
      clientFactory: () => MockClient((_) async => http.Response('', 302)),
    );
    await expectLater(
      source.query(FakeClock(), const Duration(seconds: 1)),
      throwsA(isA<TrueTimeException>()),
    );
  });
  test('HTTP Date rejects weekday mismatch and normalized overflow', () {
    expect(
      () => parseHttpDate('Mon, 11 Nov 2026 00:00:00 GMT'),
      throwsA(isA<TrueTimeException>()),
    );
    expect(
      () => parseHttpDate('Wed, 11 Nov 2026 24:00:00 GMT'),
      throwsA(isA<TrueTimeException>()),
    );
  });

  test('HTTPS cancellation closes the owned client immediately', () async {
    final client = PendingClient();
    final signal = CancellationSignal();
    final source = HttpsDateSource(
      url,
      providerGroup: 'example',
      clientFactory: () => client,
    );
    final result = source.query(
      FakeClock(),
      const Duration(seconds: 3),
      cancellation: signal,
    );
    final expected = expectLater(result, throwsA(isA<Exception>()));
    signal.cancel('test');
    await expected;
    expect(client.closed, isTrue);
  });
}

class PendingClient extends http.BaseClient {
  final pending = Completer<http.StreamedResponse>();
  bool closed = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      pending.future;
  @override
  void close() {
    closed = true;
    if (!pending.isCompleted) {
      pending.completeError(http.ClientException('closed'));
    }
  }
}
