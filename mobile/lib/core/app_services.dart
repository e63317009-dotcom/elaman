/// SmartTrip Ethiopia
///
/// Centralized application dependency container.
///
/// Architecture:
///
/// AppServices
///   ├── ApiClient
///   ├── AuthService
///   │     └── FlutterSecureStorage
///   ├── BookingService
///   │     └── ApiClient
///   ├── AuditLogLoader (/api/audit-logs -> public.audit_logs)
///   │     └── ApiClient
///   ├── PaymentService
///   ├── NotificationService
///   └── TransportService
///
/// Design principles:
/// - Single shared HTTP client.
/// - Explicit dependency injection.
/// - Lazy service initialization.
/// - Centralized session restoration.
/// - Idempotent application initialization.
/// - No hardcoded credentials or user identifiers.
/// - No mock booking or audit data.
///
/// Note:
/// PaymentService, NotificationService and TransportService
/// are registered only when their existing constructors and
/// implementations are verified. They are not instantiated
/// speculatively in this service container.

library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../screens/audit_logs_screen.dart';
import '../services/auth_service.dart';
import '../services/booking_service.dart';
import 'api_client.dart';

/// Application-wide service container.
///
/// Access through:
/// - `AppServices.instance.apiClient`
/// - `AppServices.instance.authService`
/// - `AppServices.instance.bookingService`
/// - `AppServices.instance.auditLogLoader`
class AppServices {
  AppServices._internal();

  /// The single application-wide instance.
  static final AppServices instance = AppServices._internal();

  /// Secure storage configuration.
  ///
  /// Authentication credentials must never be stored in
  /// ordinary application preferences.
  static const FlutterSecureStorage secureStorage = FlutterSecureStorage();

  /// Shared HTTP client.
  ///
  /// All authenticated services should use this instance.
  late final ApiClient apiClient = ApiClient();

  /// Authentication service.
  ///
  /// Uses the same ApiClient as the booking service.
  late final AuthService authService = AuthService(
    apiClient: apiClient,
    secureStorage: secureStorage,
  );

  /// Booking service.
  ///
  /// The backend remains authoritative for:
  /// - Seat availability.
  /// - Fare calculation.
  /// - Booking status.
  /// - Booking reference.
  late final BookingService bookingService = BookingService(
    apiClient: apiClient,
  );

  /// Audit log loader wired to `GET /api/audit-logs`, backed by
  /// `public.audit_logs` in the `SmartTrip Ethiopia` database.
  late final AuditLogLoader auditLogLoader = _loadAuditLogsFromApi;

  Future<void>? _initializationFuture;

  bool _isInitialized = false;

  bool _isInitializing = false;

  /// Indicates whether initialization has completed.
  bool get isInitialized => _isInitialized;

  /// Indicates whether initialization is in progress.
  bool get isInitializing => _isInitializing;

  /// Initializes shared application dependencies and restores
  /// the user's authentication session.
  ///
  /// Multiple calls share one initialization operation.
  Future<void> initialize() {
    if (_isInitialized) {
      return Future<void>.value();
    }

    return _initializationFuture ??= _initializeInternal();
  }

  Future<void> _initializeInternal() async {
    _isInitializing = true;

    try {
      // Restore the previously saved authentication session.
      //
      // The AuthService is responsible for validating and
      // restoring its stored credentials.
      await authService.restoreSession();

      _isInitialized = true;
    } catch (error, stackTrace) {
      // Session restoration failure should not prevent the
      // user from opening the application.
      //
      // The login flow can authenticate the user again.
      debugPrint('SmartTrip: Session restoration failed.');

      debugPrint('SmartTrip initialization details: $error');

      debugPrintStack(stackTrace: stackTrace);

      _isInitialized = true;
    } finally {
      _isInitializing = false;
    }
  }

  /// Fetches and parses audit log entries from the backend API.
  Future<List<AuditLogEntry>> _loadAuditLogsFromApi() async {
    final dynamic client = apiClient;
    final Object? rawResponse = await _requestAuditLogs(client);
    final Object? decoded = _decodeIfJsonString(rawResponse);
    final List<dynamic> rows = _extractAuditRows(decoded);

    final List<AuditLogEntry> parsed = <AuditLogEntry>[];
    for (final dynamic item in rows) {
      if (item is AuditLogEntry) {
        parsed.add(item);
      } else if (item is Map) {
        parsed.add(
          AuditLogEntry.fromJson(
            item.map<String, dynamic>(
              (dynamic key, dynamic value) =>
                  MapEntry<String, dynamic>(key.toString(), value),
            ),
          ),
        );
      }
    }

    return List<AuditLogEntry>.unmodifiable(parsed);
  }

  Future<Object?> _requestAuditLogs(dynamic client) async {
    try {
      return await client.get(
        '/api/audit-logs',
        queryParameters: <String, dynamic>{'limit': 200},
      );
    } catch (_) {}

    try {
      return await client.get('/api/audit-logs?limit=200');
    } catch (_) {}

    try {
      return await client.get('/api/audit-logs');
    } catch (_) {}

    try {
      return await client.getJson('/api/audit-logs');
    } catch (_) {}

    return client.get('api/audit-logs');
  }

  Object? _decodeIfJsonString(Object? value) {
    if (value is! String) return value;
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return const <dynamic>[];
    try {
      return jsonDecode(trimmed);
    } catch (_) {
      return value;
    }
  }

  List<dynamic> _extractAuditRows(Object? payload) {
    if (payload is List<dynamic>) {
      return payload;
    }
    if (payload is Map) {
      final Object? candidate =
          payload['items'] ??
          payload['data'] ??
          payload['logs'] ??
          payload['audit_logs'] ??
          payload['results'];
      if (candidate is List<dynamic>) {
        return candidate;
      }
      if (candidate is Map) {
        final Object? nested =
            candidate['items'] ??
            candidate['data'] ??
            candidate['logs'] ??
            candidate['results'];
        if (nested is List<dynamic>) {
          return nested;
        }
      }
    }
    return const <dynamic>[];
  }

  /// Logs out the current user.
  ///
  /// Authentication credentials are cleared through AuthService.
  /// Other application services remain available.
  Future<void> logout() async {
    await authService.logout();
  }

  /// Clears the shared API authentication token.
  ///
  /// Use this only when the authentication service has already
  /// invalidated the local session.
  void clearApiAuthentication() {
    apiClient.clearAccessToken();
  }
}
