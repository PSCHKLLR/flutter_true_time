# Scoped secure-anchor recovery

Issue #86 is resolved with explicit recovery for positively identifiable corrupt version-2 anchor data and diagnostic-only outcomes for ambiguous native failures. Ordinary restore/load never deletes a record. The network clock remains independent of recovery; failed persistence does not revoke a fresh live anchor.

```dart
final store = SecureAnchorStore.open(persistence);
final outcome = await store.recoverCorruptRecord();
```

Use the same cached store for all engines and recovery in one isolate. Maintain exclusive namespace ownership against other isolates/processes and direct plugin/native access. The method returns an enum without raw record data, boot/installation values, native error strings, or key material. It emits no engine event; observe its explicit result separately from restoreRejections/storageFailed diagnostics. Recovery is provided by the `SecureAnchorStoreRecovery` extension, preserving the 3.0 store interface and application-owned members.

| AnchorRecoveryOutcome | Meaning and effect |
| --- | --- |
| noReadableRecord | Native read returned null. No deletion; this cannot distinguish absence from every native unreadability case. |
| validRecord | Recognized v2 record passed structural validation. No deletion, even if trusted restore would reject age, policy, or boot evidence. |
| schemaUnsupported | Another positive integer schema version. Preserve it. |
| unrecognizedFormat | Malformed JSON, non-object JSON, or no recognizable positive integer version. Preserve it because schema cannot be proved. |
| storageUnavailable | Read threw, including lock/access, timeout, decryption, or generic native errors. Preserve data; no permanent-corruption inference. |
| removed | Recognized integer schema 2 failed field validation; the one anchor-key delete completed. This grants no time trust. |
| deleteFailed | The single scoped delete attempt threw. Do not claim that storage changed or remained intact; preserve unrelated keys and report the outcome. |
| alreadyAttempted | This cached store already attempted a delete, successfully or otherwise. No new delete. |
| unsupportedStore | External store implementation has no built-in recovery capability. Preserve data. |

The delete allowance belongs to the cached namespace/store object in an isolate and resets with that cache's lifetime. Non-deleting observations do not consume it, so access recovery can be checked later. There is no automatic retry loop. A caller timeout does not cancel or release a running operation. The backend serializes read/classify/delete, load, and JSON-snapshotted writes through actual completion. A preceding fresh valid write prevents deletion; a queued later write runs after recovery and survives. A stalled native operation can delay persistence/recovery, but the engine can still publish fresh readiness.

No deleteAll, namespace reset, key regeneration, or algorithm migration is requested by this recovery path. Android resetOnError and migrateOnAlgorithmChange are explicitly false. An Android cipher mismatch may therefore leave persistence unavailable until the host resolves the migration; the package does not discard key material to restore availability. A fresh live UTC anchor remains usable even if saving fails. Unparseable/unknown data and native-only unreadability deliberately have no deletion recovery here.

## Pinned dependency source audit

The following is a static review of packages pinned in pubspec.lock on 2026-12-11. It records source behavior, not executed native qualification. The local cache's package source paths below can be checked against the versioned package archives linked in the table. Reassess these observations when the resolved native dependencies change. Platform errors can also be affected by OS/build, lock state, backup transport, and migration history.

| Package/version | Source observations | Conservative decision |
| --- | --- | --- |
| [flutter_secure_storage 11.2.0](https://pub.dev/packages/flutter_secure_storage/versions/11.2.0) Android | FlutterSecureStorage.java:55–69 retries after handleStorageError; :1323–1344 gates key deletion on resetOnError. FlutterSecureStoragePlugin.java:271–283 can deleteAll after broad failure. FlutterSecureStorage.java:1023–1070 separately gates mismatch migration/reset; :623–655 can delete old cipher keys during migration. Paths are under android/src/main/java/com/it_nomads/fluttersecurestorage/. Both option defaults are true in lib/options/android_options.dart:51–53. | Disable both reset and migration. Generic failures never authorize anchor deletion. Explicit Dart recovery uses only delete(key), not deleteAll. |
| [flutter_secure_storage_darwin 0.4.3](https://pub.dev/packages/flutter_secure_storage_darwin/versions/0.4.3) | Sources/flutter_secure_storage_darwin/FlutterSecureStorageDarwinPlugin.swift:207–221 forwards generic error code and OSStatus details. FlutterSecureStorage.swift:591–598 maps item-not-found to null; invalid UTF-8 can also yield nil after a successful lookup. Paths are under darwin/flutter_secure_storage_darwin/. | OSStatus/access information is not a universal permanent-corruption signal. Preserve failed and null reads. |
| [flutter_secure_storage_linux 3.0.3](https://pub.dev/packages/flutter_secure_storage_linux/versions/3.0.3) | linux/include/Secret.hpp:88–101 distinguishes KeyringLocked, SecretNotFound, and generic libsecret errors; :245–300 covers unavailable service, alias, and unlock failures. linux/flutter_secure_storage_linux_plugin.cc:157–168 forwards native/StorageError failures. Secret.hpp:177–183 erases one logical key from shared backend JSON. | Preserve lock/service/StorageError failures. Dart serialization does not coordinate external native writers or make shared-object updates cross-process atomic. |
| [flutter_secure_storage_windows 4.2.2](https://pub.dev/packages/flutter_secure_storage_windows/versions/4.2.2) | windows/flutter_secure_storage_windows_plugin.cpp:393–396 forwards generic textual errors. Read initializes nullopt at :549; absent encryption keys (:551–553) and BCryptDecrypt failure (:640–655,677) can also return nullopt. | A null read cannot universally distinguish missing data from decryption failure. Never infer corruption from null or generic text. |
| [flutter_secure_storage_web 2.1.1](https://pub.dev/packages/flutter_secure_storage_web/versions/2.1.1) | lib/flutter_secure_storage_web.dart:250–286 catches decryption-path exceptions and returns null; other browser/storage failures can escape. | Preserve unreadable/ambiguous data. No claim that every crypto failure is observable as an exception. |

Unit and method-channel tests cover malformed/unknown data, valid records, generic native errors, later access recovery, delete failures, unrelated keys, write ordering, caller timeout, and live readiness. These fixtures establish the package's conservative decisions; they do not qualify actual keyring, Keychain, Keystore, Windows crypto, browser crypto, backup, or OS unlock behavior. Those platform/device requirements remain tracked separately, including #89.
