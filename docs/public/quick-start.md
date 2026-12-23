---
title: Quick start
description: Initialize the package and wait for a usable time reading.
---

## Read the clock on a native platform

Install the [published release](installation.md) and call this function from your app after its startup. The readiness wait returns a reading already sampled against the current policy.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_true_time/flutter_true_time.dart';

Future<void> logNetworkTime() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await TrueTime.initialize();
    final reading = await TrueTime.waitUntilReady();
    debugPrint(reading.utc.toIso8601String());
    debugPrint('Estimated uncertainty: ${reading.uncertainty}');
  } on TrueTimeException catch (error) {
    debugPrint('Network time unavailable: ${error.code}');
  }
}
```

Initialization starts synchronization and waits for the bounded restore attempt. A fresh sync or a valid restored anchor can satisfy the separate readiness wait. Its default timeout is five seconds.

Await `TrueTime.dispose()` when your app no longer needs the shared clock. If you need a reading later, sample it again and check its availability. Browser apps need [explicit web sources](platform-support.md#browser-configuration).
