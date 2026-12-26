---
title: Configuration
description: Set freshness limits, choose sources and manage saved anchors in Flutter True Time 3.1.3.
---

## Read policy

Pass a `TrueTimeConfig` to `TrueTime.initialize(config: ...)`. Start with the defaults and decide how much uncertainty the operation can tolerate.

| Setting | Default |
| --- | --- |
| Foreground refresh interval | 30 minutes |
| Timeout per source | 3 seconds |
| Collection deadline per sync | 5 seconds |
| Minimum evidence | Two sources from two named provider groups |
| Maximum anchor age | 24 hours |
| Maximum uncertainty | 5 seconds |
| Drift budget | 100 ppm |

At 100 ppm, each offline hour adds 360 ms to the estimated uncertainty on top of source and sampling error. A reading can therefore become stale well before the age limit. See the [configuration model](https://github.com/PSCHKLLR/flutter_true_time/blob/v3.1.3/lib/src/models.dart).

## Sources and storage

When you omit `sources` on native platforms, the facade queries `time.cloudflare.com` and `ntp.netnod.se`. Check that your network permits NTP. Web clients need [explicit HTTPS sources](platform-support.md#browser-configuration).

Each source's `sourceTimeout` starts when a concurrency slot opens and includes synchronous work in `TimeSource.query`. Samples received at or after the deadline cannot vote. Other sources can still form a quorum.

Give each custom source a unique ID containing at least one non-whitespace character. If you use a custom clock with persistence, give it a nonempty clock domain.

The default anchor stays in memory. To enable storage, pass `persistence: PersistenceConfig(namespace: 'com.example.my_app')` at initialization, using your own namespace. Coordinate a single writer per namespace across engines, isolates and processes. The optional `MonotonicAnchorStore` can reject older comparable writes through one shared backend in one isolate. It cannot coordinate other processes.

Await `TrueTime.dispose()` before changing initialization options. See the [facade](https://github.com/PSCHKLLR/flutter_true_time/blob/v3.1.3/lib/src/facade.dart) and [restart requirements](troubleshooting.md#after-a-restart).
