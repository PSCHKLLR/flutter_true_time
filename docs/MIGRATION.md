# Migration

## Version 3.1.0

The original `TimeEventKind` values, `TimeEvent` constructor and interface, and
engine/store implicit interfaces are preserved. Existing exhaustive event
switches and implementations continue to compile. Typed rejection reasons are
available separately through `TrueTime.restoreRejections` or
`engine.restoreRejections`; subscribing is optional.

Engine `loadAdvisoryHint()` and `restoreRejections` use the named extension
`TrueTimeEnginePersistence`; store recovery uses `SecureAnchorStoreRecovery`.
Normal package imports expose them. Add those extension names to selective
`show` imports when using the new APIs. Existing instance members take Dart's
normal precedence; use an explicit extension override to select the package API.
External engine implementations without built-in state return null hints and an
empty rejection stream; external secure-store implementations return
`AnchorRecoveryOutcome.unsupportedStore` without deleting anything.

Valid version-2 anchors written by 3.0.0 remain readable with the same policy,
clock domain, verified epoch, and namespace. Advisory hints do not establish
trusted current time. Recovery remains explicit and preserves ambiguous data.

Android secure-storage `resetOnError` and `migrateOnAlgorithmChange` are now
explicitly false. Cipher algorithms, namespaces, and dependency versions are
unchanged. Hosts relying on automatic cipher migration must investigate and
manage that migration explicitly; generic native errors no longer authorize
discarding key material. Fresh synchronized time remains available when
persistence is inaccessible. This does not establish physical-device backup or
Keystore qualification.

## Version 3.0.0

### HTTPS source identities

`HttpsDateSource` IDs changed from URL-based strings to opaque IDs for origins. Use
the configured source's `id` when matching readings or sync failures. Use your
own provider labels for display. Paths and queries on the same HTTPS origin
share an ID. The HTTPS configuration key also changed to a digest. Treat both
values as opaque.

Given a configured HTTPS `source`, a `reading` from `TrueTime.read()`, and a
`SyncOutcome` named `outcome`, this was the URL-based lookup before 3.0.0.

```dart
final sourceId = 'https:${source.url}';
final usedSource = reading.sourceIds.contains(sourceId);
final failure = outcome.failures[sourceId];
```

In 3.0.0, match the ID supplied by the source.

```dart
final usedSource = reading.sourceIds.contains(source.id);
final failure = outcome.failures[source.id];
```

Transport errors now use sanitized diagnostics. When querying a source directly,
handle a `TrueTimeException` by its code, such as `httpTransport` or
`sourceTimeout`. For `TrueTime.forceResync()`, use `SyncOutcome.failures` to look
up a failure by source ID. Check your configuration separately when diagnosing
endpoint issues. Error text and source IDs no longer expose the request URI.

A saved anchor from an older configuration that included an `HttpsDateSource` fails
the upgraded trust-policy check. Keep the same persistence namespace and allow
one successful online sync so the engine can save current anchor evidence.
After initialization, wait for readiness before reading trusted UTC.

```dart
final reading = await TrueTime.waitUntilReady();
```

Later offline restoration requires a successful write and a platform and
storage setup that can prove continuity. See the [persistence policy](SPECIFICATION.md#persistence-and-restart-policy).

### Expose Age on cross-origin Web responses

Before 3.0.0, a cross-origin HEAD response could omit `Age` or hide it from
the browser. For example, a response with these headers could supply time.

```http
Date: Sat, 05 Dec 2026 10:00:00 GMT
Cache-Control: no-store
Access-Control-Allow-Origin: https://app.example.com
Access-Control-Expose-Headers: Date
```

In 3.0.0, each cross-origin endpoint must return `Age: 0` and expose it along
with `Date`. Configure the successful HEAD response like this, with a current
server-generated `Date` and your application's origin.

```http
Date: Sat, 05 Dec 2026 10:00:00 GMT
Cache-Control: no-store
Age: 0
Access-Control-Allow-Origin: https://app.example.com
Access-Control-Expose-Headers: Date, Age
```

Return these headers on an uncached HTTPS response that passes normal TLS
validation. A missing, hidden or nonzero `Age` excludes a cross-origin source
from synchronization. Native and same-origin Web endpoints may omit `Age` or
send zero. Keep enough independently operated sources to meet your configured
quorum.

## Version 2.0.0 TrueTime API rename

Replace `TrustedTime` with `TrueTime`, `TrustedTimeEngine` with `TrueTimeEngine`, `TrustedTimeConfig` with `TrueTimeConfig`, and `TrustedTimeException` with `TrueTimeException`. This is a breaking rename without compatibility aliases. Package imports, method names, and persisted anchor schema v2 are unchanged. Versions through 1.0.0 use the old names; set your dependency to `flutter_true_time: ^2.0.0` for the new API.

## Migrate from trusted_time

Replace the `trusted_time` dependency with `flutter_true_time`. Install the
current compatible release from pub.dev. See [published versions](https://pub.dev/packages/flutter_true_time).

```sh
flutter pub add flutter_true_time
```

- Import `package:flutter_true_time/flutter_true_time.dart` and use `TrueTime`. Import `package:flutter_true_time/core.dart` for `TrueTimeEngine` without the Flutter facade. See the [2.0.0 rename](#version-200-truetime-api-rename) for the complete type mapping.
- Require Flutter >=3.41.0 and Dart >=3.11.0. Resolve dependencies with the SDK actually being tested; do not reuse a newer SDK's lockfile as minimum-version evidence.
- Strict now() throws for unavailable or stale time. read() includes metadata, estimate() returns null without continuity, and no API silently uses system time.
- Opt into secure persistence with PersistenceConfig(namespace: 'your.unique.application'). Android/Linux restore only within a verified boot; Apple/Windows/web restart behavior is intentionally fail-closed by default.
- Custom TimeSource implementations must add an immutable configurationKey and accept CancellationSignal? cancellation in query(). Register transport cleanup before I/O and honor the provided timeout/cancellation.
- Custom MonotonicClock implementations must expose ClockCapabilities and sample uncertainty. Set supportsBootEpoch only when the paired BootEpochProvider is qualified for that exact clock domain.
- Injected stores still read/write maps, but records must use AnchorRecord's version-2 schema. Version-1 records are discarded. SerializingAnchorStore preserves ordering across engines sharing the same backend object.
- The Flutter facade keeps omitted initialization options. Newly supplied equivalent source values are accepted; explicit conflicting options require dispose() first.
- UTC corrections can go backward. Use a monotonic timer for elapsed durations and a separate identifier/order mechanism for events.

No NTS authLevel, timezone helper, legacy testing override, or OS background-sync API is emulated. isAuthenticated remains false. Use independent injected engines in tests, and dispose every facade instance in tearDown.

Provider labels are case sensitive. Every casing of `unknown` is excluded
from provider-group evidence.
