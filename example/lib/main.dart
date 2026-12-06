import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_true_time/flutter_true_time.dart';

void main() => runApp(const MaterialApp(home: ClockDemo()));

class ClockDemo extends StatefulWidget {
  const ClockDemo({
    super.key,
    this.sources,
    this.clock,
    this.enablePersistence = true,
  });
  final bool enablePersistence;
  final List<TimeSource>? sources;
  final MonotonicClock? clock;
  @override
  State<ClockDemo> createState() => _ClockDemoState();
}

class _ClockDemoState extends State<ClockDemo> {
  StreamSubscription<TimeEvent>? _events;
  Timer? _ticker;
  bool _started = false, _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  List<TimeSource>? _sources() {
    if (widget.sources != null || !kIsWeb) return widget.sources;
    const endpointA = String.fromEnvironment('TRUE_TIME_HTTPS_A');
    const endpointB = String.fromEnvironment('TRUE_TIME_HTTPS_B');
    const providerA = String.fromEnvironment('TRUE_TIME_PROVIDER_A');
    const providerB = String.fromEnvironment('TRUE_TIME_PROVIDER_B');
    if ([endpointA, endpointB, providerA, providerB].any((s) => s.isEmpty)) {
      throw const TrueTimeException(
        'sourcesRequired',
        'Configure two independent HTTPS endpoints and provider names with TRUE_TIME_HTTPS_A/B and TRUE_TIME_PROVIDER_A/B dart-defines.',
      );
    }
    return [
      HttpsDateSource(Uri.parse(endpointA), providerGroup: providerA),
      HttpsDateSource(Uri.parse(endpointB), providerGroup: providerB),
    ];
  }

  Future<void> _start() async {
    try {
      await TrueTime.initialize(
        sources: _sources(),
        clock: widget.clock,
        persistence: widget.enablePersistence
            ? PersistenceConfig(
                namespace: 'dev.pschkllr.flutter_true_time_example',
              )
            : null,
      );
      if (!mounted) return;
      _events = TrueTime.events.listen((event) {
        if (!mounted) return;
        switch (event.kind) {
          case TimeEventKind.synchronized:
            setState(() => _error = null);
          case TimeEventKind.availabilityChanged:
            setState(() {});
          default:
            break;
        }
      });
      setState(() => _started = true);
      // Update the displayed UTC and uncertainty between availability events.
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      await TrueTime.waitUntilReady();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _sync() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await TrueTime.forceResync();
      if (!outcome.success && mounted) {
        setState(() => _error = outcome.error.toString());
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    _ticker?.cancel();
    unawaited(TrueTime.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    TimeReading? reading;
    String? samplingError;
    if (_started) {
      try {
        reading = TrueTime.estimate();
      } catch (error) {
        samplingError = error.toString();
      }
    }
    final label = switch (reading?.availability) {
      TimeAvailability.ready => 'Ready',
      TimeAvailability.stale => 'Stale estimate',
      _ => 'Unavailable',
    };
    final error = samplingError ?? _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Trusted UTC clock')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              reading?.utc.toIso8601String() ?? 'UTC time unavailable',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            Text(label),
            if (reading != null) ...[
              Text(
                'Estimated uncertainty: ±${reading.uncertainty.inMilliseconds} ms',
              ),
              Text('Anchor age: ${reading.anchorAge.inSeconds} seconds'),
              Text(
                'Independent provider labels: ${reading.providerGroupCount}',
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'Network-derived estimate. Not cryptographically authenticated.',
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(error),
              ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _started && !_busy ? _sync : null,
              child: Text(_busy ? 'Synchronizing…' : 'Synchronize'),
            ),
          ],
        ),
      ),
    );
  }
}
