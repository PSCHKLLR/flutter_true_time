---
title: Examples
description: Try the Flutter True Time 3.1.1 example and interpret the clock display.
---

## Native setup

Use the [quick start](quick-start.md) in your own app or follow the [example instructions](https://github.com/PSCHKLLR/flutter_true_time/blob/v3.1.1/example/README.md) with a connected native target. The [demo](https://github.com/PSCHKLLR/flutter_true_time/blob/v3.1.1/example/lib/main.dart) enables persistence and uses the two default NTP providers.

Choose **Synchronize** to request a fresh reading. **Ready** means the sampled time meets policy. **Stale estimate** shows projected time with its uncertainty after a limit expires. **Unavailable** means the app cannot sample a continuous anchor.

## Web setup

In the same example, supply all four Dart defines using endpoints you control or have permission to query. Set `TRUE_TIME_HTTPS_A` and `TRUE_TIME_HTTPS_B` to the endpoint URLs and `TRUE_TIME_PROVIDER_A` and `TRUE_TIME_PROVIDER_B` to their respective independent operators. Two labels for the same service cannot establish independence.

Without the endpoints, the browser demo can build but shows unavailable time. If synchronization fails, check the [browser response headers](platform-support.md#browser-configuration) for each endpoint.
