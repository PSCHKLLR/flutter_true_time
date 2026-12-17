---
title: Platform support
description: Choose time sources and check restart requirements on each Flutter platform.
---

## Declared platforms

The [3.1.1 plugin](https://github.com/PSCHKLLR/flutter_true_time/blob/v3.1.1/pubspec.yaml) declares Android, iOS, Linux, macOS, web and Windows. Test sleep, resume and offline restart on your target devices. Physical lifecycle behavior remains unqualified.

## Platform differences

Native apps can use the default NTP sources. The Android bridge declares the `INTERNET` permission. Sandboxed macOS apps need the network client entitlement.

| Platform | Restart with the default providers |
| --- | --- |
| Android API 24+ | Opt-in storage needs matching boot count, installation marker and clock domain. |
| Linux | Opt-in storage needs a matching kernel boot UUID and application scope. |
| iOS, macOS and Windows | Plan for a fresh sync on launch. |
| Web | Configure HTTPS sources and sync again after a page or browser restart. |

A saved anchor must also pass the current policy checks. See [offline behavior](troubleshooting.md#after-a-restart).

## Browser configuration

Supply two `HttpsDateSource` instances operated by independent providers for the default policy. Each endpoint must accept HTTPS HEAD requests with normal TLS verification, avoid redirects and return an accessible `Date` header and `Cache-Control: no-store`.

For cross-origin requests, allow the app’s origin, return `Age: 0` and include `Access-Control-Expose-Headers: Date, Age`. Native and same-origin responses may omit `Age` or return zero. Check the headers visible to the app in the browser before [running the web example](examples.md#web-setup).
