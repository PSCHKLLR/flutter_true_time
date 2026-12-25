import 'cancellation.dart';
import 'models.dart';
import 'portable_timer.dart';

/// The caller observes [actual] and owns its permit through settlement.
/// [elapsed] includes synchronous work done before the future was returned.
Future<T> awaitSource<T>(
  Future<T> actual, {
  required Duration timeout,
  required Duration Function() elapsed,
  required CancellationSignal signal,
  required void Function() checkCycle,
}) async {
  Never expire() {
    checkCycle();
    signal.cancel('sourceTimeout');
    throw const TrueTimeException('sourceTimeout', 'Source query timed out');
  }

  checkCycle();
  final remaining = timeout - elapsed();
  if (remaining <= Duration.zero) expire();
  final value = await signal
      .race(actual)
      .portableTimeout(remaining, onTimeout: expire);
  // A chain of microtasks can deliver a late value before the timer runs.
  if (elapsed() >= timeout) expire();
  return value;
}
