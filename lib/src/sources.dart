import 'dart:convert';
import 'cancellation.dart';
import 'dart:async';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'clock.dart';
import 'models.dart';
import 'portable_timer.dart';
import 'ntp_stub.dart' if (dart.library.io) 'ntp_io.dart' as ntp;

class TimeSample {
  TimeSample({
    required this.utc,
    required this.at,
    required this.uncertainty,
    this.endpointIdentity,
  });
  final String? endpointIdentity;
  final DateTime utc;

  /// Pairing in the current monotonic session, at or before engine receipt.
  final ClockSnapshot at;
  final Duration uncertainty;
}

abstract interface class TimeSource {
  /// Stable, unique ID containing at least one non-whitespace character.
  /// Readings and persisted anchors preserve the exact string.
  String get id;

  /// Canonical endpoint identity. Aliases must not inflate quorum.
  String get endpoint;

  /// Operator identity. Empty/unknown groups cannot satisfy diversity.
  String get providerGroup;

  /// Stable identity of immutable source configuration (including trust options).
  String get configurationKey;
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  });
}

class NtpSource implements TimeSource {
  const NtpSource(this.host, {required this.providerGroup, this.port = 123});
  final String host;
  final int port;
  @override
  final String providerGroup;
  @override
  String get id => 'ntp:$host:$port';
  @override
  String get endpoint => id.toLowerCase();
  @override
  String get configurationKey =>
      jsonEncode(['ntp', host.toLowerCase(), port, providerGroup.trim()]);
  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) => ntp.queryNtp(host, port, clock, timeout, cancellation: cancellation);
}

/// Coarse HTTPS Date time from a HEAD response with no-store.
/// Cross-origin browser responses must expose Date and an explicit Age: 0.
class HttpsDateSource implements TimeSource {
  HttpsDateSource(
    this.url, {
    required this.providerGroup,
    http.Client Function()? clientFactory,
    String? configurationIdentity,
  }) : _clientFactory = clientFactory ?? http.Client.new,
       _configurationIdentity =
           configurationIdentity ??
           (clientFactory == null
               ? 'default-client'
               : identityHashCode(clientFactory).toString()) {
    if (url.scheme != 'https' ||
        url.userInfo.isNotEmpty ||
        !url.hasAuthority ||
        url.fragment.isNotEmpty) {
      throw ArgumentError('Require HTTPS without credentials or fragments');
    }
  }
  final Uri url;
  final http.Client Function() _clientFactory;
  final String _configurationIdentity;
  @override
  final String providerGroup;

  /// Stable opaque identity for this HTTPS origin in readings and records.
  @override
  late final String id = 'https:${sha256.convert(utf8.encode(endpoint))}';
  @override
  String get endpoint => 'https://${url.host.toLowerCase()}:${url.port}';
  @override
  late final String configurationKey = sha256
      .convert(
        utf8.encode(
          jsonEncode([
            'https-date',
            url.toString(),
            providerGroup.trim(),
            _configurationIdentity,
          ]),
        ),
      )
      .toString();

  bool get _requiresExplicitAge {
    if (!const bool.fromEnvironment('dart.library.js_interop')) return false;
    final page = Uri.base;
    return !page.hasAuthority ||
        (page.scheme != 'http' && page.scheme != 'https') ||
        page.origin != url.origin;
  }

  void _checkCancellation(CancellationSignal? cancellation) {
    if (cancellation?.isCancelled ?? false) {
      throw const TrueTimeException('cancelled', 'HTTPS source cancelled');
    }
  }

  Future<http.StreamedResponse> _send(
    Duration timeout,
    CancellationSignal? cancellation,
  ) async {
    try {
      final client = _clientFactory();
      void Function()? detach;
      try {
        _checkCancellation(cancellation);
        detach = cancellation?.onCancel(client.close);
        final request = http.Request('HEAD', url)..followRedirects = false;
        final operation = client.send(request);
        return await (cancellation == null
                ? operation
                : cancellation.race(operation))
            .portableTimeout(timeout);
      } finally {
        detach?.call();
        client.close();
      }
    } on TimeoutException {
      _checkCancellation(cancellation);
      throw const TrueTimeException('sourceTimeout', 'HTTPS request timed out');
    } catch (_) {
      _checkCancellation(cancellation);
      throw const TrueTimeException('httpTransport', 'HTTPS request failed');
    }
  }

  @override
  Future<TimeSample> query(
    MonotonicClock clock,
    Duration timeout, {
    CancellationSignal? cancellation,
  }) async {
    _checkCancellation(cancellation);
    final start = clock.snapshot();
    final response = await _send(timeout, cancellation);
    _checkCancellation(cancellation);
    final end = clock.snapshot();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const TrueTimeException(
        'httpStatus',
        'HTTPS source did not succeed',
      );
    }
    final age = response.headers['age'];
    final cache = response.headers['cache-control']?.toLowerCase() ?? '';
    final requireAge = _requiresExplicitAge;
    final ageAccepted = requireAge
        ? age?.trim() == '0'
        : age == null || int.tryParse(age) == 0;
    if (!cache.split(',').map((s) => s.trim()).contains('no-store') ||
        !ageAccepted) {
      throw TrueTimeException(
        'cachedResponse',
        requireAge
            ? 'Require no-store and visible Age: 0 for cross-origin HTTPS'
            : 'Require no-store and absent/zero Age',
      );
    }
    final utc = parseHttpDate(response.headers['date']);
    if (start.sessionId != end.sessionId || end.elapsed < start.elapsed) {
      throw const TrueTimeException(
        'continuityLost',
        'Clock changed during request',
      );
    }
    final rtt = end.elapsed - start.elapsed;
    return TimeSample(
      utc: utc,
      at: ClockSnapshot(
        start.elapsed + rtt ~/ 2,
        start.sessionId,
        uncertainty: start.uncertainty > end.uncertainty
            ? start.uncertainty
            : end.uncertainty,
      ),
      uncertainty: const Duration(seconds: 1) + rtt ~/ 2,
    );
  }
}

DateTime parseHttpDate(String? value) {
  final parts = (value ?? '').split(' ');
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  const days = ['Mon,', 'Tue,', 'Wed,', 'Thu,', 'Fri,', 'Sat,', 'Sun,'];
  if (parts.length != 6 || !days.contains(parts[0]) || parts[5] != 'GMT') {
    throw const TrueTimeException(
      'invalidDate',
      'Missing or invalid HTTP Date',
    );
  }
  final time = parts[4].split(':');
  final month = months.indexOf(parts[2]) + 1;
  final day = int.tryParse(parts[1]), year = int.tryParse(parts[3]);
  final hour = time.length == 3 ? int.tryParse(time[0]) : null;
  final minute = time.length == 3 ? int.tryParse(time[1]) : null;
  final second = time.length == 3 ? int.tryParse(time[2]) : null;
  if (month == 0 ||
      day == null ||
      year == null ||
      hour == null ||
      minute == null ||
      second == null ||
      year < 2020 ||
      year > 2100 ||
      hour < 0 ||
      hour > 23 ||
      minute < 0 ||
      minute > 59 ||
      second < 0 ||
      second > 59) {
    throw const TrueTimeException(
      'invalidDate',
      'Invalid HTTP calendar fields',
    );
  }
  final date = DateTime.utc(year, month, day, hour, minute, second);
  if (date.day != day || days[date.weekday - 1] != parts[0]) {
    throw const TrueTimeException('invalidDate', 'Invalid HTTP calendar date');
  }
  return date;
}
