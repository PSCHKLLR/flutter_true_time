import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'persistence.dart';

/// Sanitized result of explicit, narrowly scoped anchor recovery.
/// A null native read may mean absence or unreadability on some platforms.
enum AnchorRecoveryOutcome {
  noReadableRecord,
  validRecord,
  schemaUnsupported,
  unrecognizedFormat,
  storageUnavailable,
  removed,
  deleteFailed,
  alreadyAttempted,
  unsupportedStore,
}

/// One encrypted complete-record value, isolated by the host's namespace.
/// Reuses the backend object so the engine's serial writer survives facade reset.
class SecureAnchorStore implements AnchorStore {
  SecureAnchorStore._(this.config)
    : _storage = FlutterSecureStorage(
        aOptions: AndroidOptions(
          storageNamespace: '${config.namespace}.true_time',
          // Neither broad reset nor cipher migration can prove anchor-only loss.
          resetOnError: false,
          migrateOnAlgorithmChange: false,
        ),
        iOptions: IOSOptions(
          accountName: config.namespace,
          accessibility: KeychainAccessibility.first_unlock_this_device,
        ),
        mOptions: MacOsOptions(
          accountName: config.namespace,
          accessibility: KeychainAccessibility.first_unlock_this_device,
        ),
      ) {
    _recoveryOwners[this] = true;
  }
  static final Expando<bool> _recoveryOwners = Expando();
  static final Map<String, SecureAnchorStore> _stores = {};
  factory SecureAnchorStore.open(PersistenceConfig config) =>
      _stores.putIfAbsent(config.namespace, () => SecureAnchorStore._(config));
  final PersistenceConfig config;
  final FlutterSecureStorage _storage;
  Future<void> _access = Future<void>.value();
  bool _recoveryAttempted = false;
  String get _key => '${config.namespace}.flutter_true_time.anchor.v2';

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _access.then((_) => action());
    // Own the slot until actual completion and observe late failures even when
    // an engine or explicit caller has stopped waiting.
    _access = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<Map<String, Object?>?> load() => _exclusive(() async {
    final encoded = await _storage.read(key: _key);
    if (encoded == null) return null;
    final decoded = jsonDecode(encoded);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid stored anchor object');
    }
    return Map<String, Object?>.from(decoded);
  });

  @override
  Future<void> save(Map<String, Object?> record) {
    // Encode before queueing so later caller mutations cannot change the write.
    final encoded = jsonEncode(record);
    return _exclusive(() => _storage.write(key: _key, value: encoded));
  }

  /// Attempts one anchor-key deletion only for identifiable corrupt schema 2.
  ///
  /// Explicitly call this after a rejected restore if recovery is desired.
  /// Unknown formats/schemas and ambiguous native failures never authorize a
  /// deletion. The one-attempt allowance belongs to this cached store/isolate,
  /// including failed deletions. Other namespace access must use this same
  /// object; external writers and other isolates/processes are unsupported.
  /// Caller timeout never releases the read/classify/delete slot early.
  Future<AnchorRecoveryOutcome> _recoverCorruptRecord() => _exclusive(() async {
    if (_recoveryAttempted) return AnchorRecoveryOutcome.alreadyAttempted;
    final String? encoded;
    try {
      encoded = await _storage.read(key: _key);
    } catch (_) {
      return AnchorRecoveryOutcome.storageUnavailable;
    }
    if (encoded == null) return AnchorRecoveryOutcome.noReadableRecord;
    final Object? decoded;
    try {
      decoded = jsonDecode(encoded);
    } catch (_) {
      return AnchorRecoveryOutcome.unrecognizedFormat;
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] is! int ||
        (decoded['version'] as int) <= 0) {
      return AnchorRecoveryOutcome.unrecognizedFormat;
    }
    if (decoded['version'] != 2) return AnchorRecoveryOutcome.schemaUnsupported;
    try {
      AnchorRecord.fromMap(decoded);
      return AnchorRecoveryOutcome.validRecord;
    } catch (_) {
      // Schema is positively identified; field validation failed. No other
      // store operation can interleave before deleting this exact key.
    }
    _recoveryAttempted = true;
    try {
      await _storage.delete(key: _key);
      return AnchorRecoveryOutcome.removed;
    } catch (_) {
      return AnchorRecoveryOutcome.deleteFailed;
    }
  });
}

/// Explicit recovery without expanding the 3.0 secure-store interface.
extension SecureAnchorStoreRecovery on SecureAnchorStore {
  /// Built-in stores perform one guarded recovery attempt. External 3.0 store
  /// implementations have no built-in recovery capability and preserve data.
  Future<AnchorRecoveryOutcome> recoverCorruptRecord() =>
      SecureAnchorStore._recoveryOwners[this] == true
      ? _recoverCorruptRecord()
      : Future<AnchorRecoveryOutcome>.value(
          AnchorRecoveryOutcome.unsupportedStore,
        );
}
