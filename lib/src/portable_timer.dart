import 'dart:async';

// Leave room below the browser's signed 32-bit millisecond limit.
const _checkpoint = Duration(days: 20);

/// Owns one active timer. Late checkpoints count toward the original delay.
class PortableTimer {
  PortableTimer(
    Duration delay,
    void Function() callback, {
    Duration Function()? elapsed,
  }) {
    if (delay <= _checkpoint) {
      _timer = Timer(delay, callback);
      return;
    }
    final watch = Stopwatch()..start();
    void check() {
      if (_timer == null) return;
      final remaining = delay - (elapsed?.call() ?? watch.elapsed);
      if (remaining <= Duration.zero) {
        _timer = null;
        callback();
      } else {
        _timer = Timer(
          remaining > _checkpoint ? _checkpoint : remaining,
          check,
        );
      }
    }

    _timer = Timer(_checkpoint, check);
  }

  Timer? _timer;

  void cancel() {
    final timer = _timer;
    _timer = null;
    timer?.cancel();
  }
}

extension PortableTimeout<T> on Future<T> {
  Future<T> portableTimeout(Duration delay, {T Function()? onTimeout}) {
    if (delay <= _checkpoint) return timeout(delay, onTimeout: onTimeout);
    final expired = Completer<T>();
    final timer = PortableTimer(delay, () {
      expired.complete(
        Future<T>.sync(
          onTimeout ??
              () => throw TimeoutException('Future not completed', delay),
        ),
      );
    });
    return Future.any([this, expired.future]).whenComplete(timer.cancel);
  }
}
