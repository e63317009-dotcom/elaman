import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Centralized keys for sensitive SmartTrip Ethiopia data.
///
/// Never use user-provided values directly as storage keys.
abstract final class SecureStorageKeys {
  SecureStorageKeys._();

  static const String accessToken = 'auth.access_token';
  static const String refreshToken = 'auth.refresh_token';
  static const String tokenType = 'auth.token_type';
  static const String userId = 'auth.user_id';
}

/// Describes a secure-storage operation that failed.
enum SecureStorageOperation { read, write, delete, clear, contains }

/// Safe, application-level exception for storage failures.
///
/// This exception intentionally does not include stored values or tokens.
class SecureStorageException implements Exception {
  const SecureStorageException({required this.operation, this.cause});

  final SecureStorageOperation operation;
  final Object? cause;

  @override
  String toString() {
    return 'SecureStorageException: secure storage operation '
        '${operation.name} failed.';
  }
}

/// Secure local storage service for SmartTrip Ethiopia.
///
/// Uses flutter_secure_storage and the platform's secure-storage
/// implementation. On Android, the package uses encrypted storage
/// backed by Android security facilities.
///
/// Responsibilities:
/// - Store and retrieve authentication tokens.
/// - Store and retrieve approved sensitive string values.
/// - Delete individual values or authentication credentials.
/// - Prevent storage errors from silently appearing as missing data.
///
/// This service does not manage login, token refresh, HTTP requests,
/// or server-side authorization.
final class SecureStorageService {
  SecureStorageService._();

  static final SecureStorageService instance = SecureStorageService._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );

  // ---------------------------------------------------------------------------
  // Authentication tokens
  // ---------------------------------------------------------------------------

  /// Saves the access token.
  ///
  /// Empty tokens are rejected to avoid accidentally replacing a valid token
  /// with an invalid value.
  Future<void> saveAccessToken(String token) async {
    await _writeRequired(key: SecureStorageKeys.accessToken, value: token);
  }

  /// Returns the saved access token, or null if no token exists.
  Future<String?> readAccessToken() async {
    return _read(SecureStorageKeys.accessToken);
  }

  /// Saves the refresh token.
  Future<void> saveRefreshToken(String token) async {
    await _writeRequired(key: SecureStorageKeys.refreshToken, value: token);
  }

  /// Returns the saved refresh token, or null if no token exists.
  Future<String?> readRefreshToken() async {
    return _read(SecureStorageKeys.refreshToken);
  }

  /// Saves the token type returned by the backend, such as Bearer.
  Future<void> saveTokenType(String tokenType) async {
    await _writeRequired(key: SecureStorageKeys.tokenType, value: tokenType);
  }

  /// Returns the saved token type, or null if none exists.
  Future<String?> readTokenType() async {
    return _read(SecureStorageKeys.tokenType);
  }

  /// Saves the authenticated user's server-issued identifier.
  ///
  /// This value is a convenience for client-side state, not proof of identity.
  Future<void> saveUserId(String userId) async {
    await _writeRequired(key: SecureStorageKeys.userId, value: userId);
  }

  /// Returns the saved user identifier, or null if none exists.
  Future<String?> readUserId() async {
    return _read(SecureStorageKeys.userId);
  }

  /// Saves authentication credentials after a successful backend login.
  ///
  /// If a write fails, this method throws rather than reporting success.
  /// Callers should handle the exception and avoid treating the user as
  /// successfully signed in until all required writes have completed.
  Future<void> saveAuthentication({
    required String accessToken,
    String? refreshToken,
    String? tokenType,
    String? userId,
  }) async {
    _validateRequired(key: SecureStorageKeys.accessToken, value: accessToken);

    if (refreshToken != null && refreshToken.trim().isEmpty) {
      throw ArgumentError.value(
        refreshToken,
        'refreshToken',
        'Must not be empty when provided.',
      );
    }

    if (tokenType != null && tokenType.trim().isEmpty) {
      throw ArgumentError.value(
        tokenType,
        'tokenType',
        'Must not be empty when provided.',
      );
    }

    if (userId != null && userId.trim().isEmpty) {
      throw ArgumentError.value(
        userId,
        'userId',
        'Must not be empty when provided.',
      );
    }

    try {
      await _storage.write(
        key: SecureStorageKeys.accessToken,
        value: accessToken.trim(),
      );

      await _writeOptional(
        key: SecureStorageKeys.refreshToken,
        value: refreshToken,
      );

      await _writeOptional(key: SecureStorageKeys.tokenType, value: tokenType);

      await _writeOptional(key: SecureStorageKeys.userId, value: userId);
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.write,
        cause: error,
      );
    } catch (error) {
      if (error is SecureStorageException) {
        rethrow;
      }

      rethrow;
    }
  }

  /// Removes authentication-related values without deleting unrelated
  /// application secrets.
  Future<void> clearAuthentication() async {
    try {
      await _storage.delete(key: SecureStorageKeys.accessToken);
      await _storage.delete(key: SecureStorageKeys.refreshToken);
      await _storage.delete(key: SecureStorageKeys.tokenType);
      await _storage.delete(key: SecureStorageKeys.userId);
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.delete,
        cause: error,
      );
    }
  }

  /// Reports whether an access token is stored.
  ///
  /// Token expiration and validity must be checked separately.
  Future<bool> hasAccessToken() async {
    final token = await readAccessToken();
    return token != null && token.trim().isNotEmpty;
  }

  // ---------------------------------------------------------------------------
  // Generic sensitive string storage
  // ---------------------------------------------------------------------------

  /// Stores a sensitive string under an application-defined key.
  ///
  /// Prefer dedicated methods for authentication credentials.
  Future<void> writeValue({required String key, required String value}) async {
    _validateKey(key);
    _validateRequired(key: key, value: value);

    try {
      await _storage.write(key: key, value: value);
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.write,
        cause: error,
      );
    }
  }

  /// Reads a stored value, or null when the key does not exist.
  Future<String?> readValue(String key) async {
    _validateKey(key);
    return _read(key);
  }

  /// Deletes a single stored value.
  Future<void> deleteValue(String key) async {
    _validateKey(key);

    try {
      await _storage.delete(key: key);
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.delete,
        cause: error,
      );
    }
  }

  /// Checks whether a key exists.
  Future<bool> containsKey(String key) async {
    _validateKey(key);

    try {
      return await _storage.containsKey(key: key);
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.contains,
        cause: error,
      );
    }
  }

  /// Deletes all values in this secure-storage instance.
  ///
  /// Use with care. This is broader than clearing authentication.
  Future<void> clearAll() async {
    try {
      await _storage.deleteAll();
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.clear,
        cause: error,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Private implementation
  // ---------------------------------------------------------------------------

  Future<String?> _read(String key) async {
    try {
      return await _storage.read(key: key);
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.read,
        cause: error,
      );
    }
  }

  Future<void> _writeRequired({
    required String key,
    required String value,
  }) async {
    _validateRequired(key: key, value: value);

    try {
      await _storage.write(key: key, value: value.trim());
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.write,
        cause: error,
      );
    }
  }

  Future<void> _writeOptional({
    required String key,
    required String? value,
  }) async {
    if (value == null) {
      await _deleteIfPresent(key);
      return;
    }

    await _writeRequired(key: key, value: value);
  }

  Future<void> _deleteIfPresent(String key) async {
    try {
      await _storage.delete(key: key);
    } on PlatformException catch (error) {
      throw SecureStorageException(
        operation: SecureStorageOperation.delete,
        cause: error,
      );
    }
  }

  static void _validateRequired({required String key, required String value}) {
    _validateKey(key);

    if (value.trim().isEmpty) {
      throw ArgumentError.value(value, 'value', 'Must not be empty.');
    }
  }

  static void _validateKey(String key) {
    if (key.trim().isEmpty) {
      throw ArgumentError.value(key, 'key', 'Must not be empty.');
    }
  }
}
