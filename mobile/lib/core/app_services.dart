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
import '../screens/tickets_screen.dart';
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

  bool get isInitialized => _isInitialized;

  bool get isInitializing => _isInitializing;

  Future<void> initialize() {
    if (_isInitialized) return Future<void>.value();
    return _initializationFuture ??= _initializeInternal();
  }

  Future<void> _initializeInternal() async {
    _isInitializing = true;
    try {
      await authService.restoreSession();
      _isInitialized = true;
    } catch (error, stackTrace) {
      debugPrint("SmartTrip: Session restoration failed.");
      debugPrint("SmartTrip initialization details: $error");
      debugPrintStack(stackTrace: stackTrace);
      _isInitialized = true;
    } finally {
      _isInitializing = false;
    }
  }

  Future<List<AuditLogEntry>> _loadAuditLogsFromApi() async {
    final dynamic raw = await _requestAuditLogs(apiClient);
    final Object? decoded = _decodeIfJsonString(raw);
    final List<dynamic> rows = _extractAuditRows(decoded);
    final List<AuditLogEntry> parsed = <AuditLogEntry>[];
    for (final dynamic item in rows) {
      if (item is AuditLogEntry) {
        parsed.add(item);
      } else if (item is Map) {
        parsed.add(
          AuditLogEntry.fromJson(
            item.map<String, dynamic>(
              (dynamic k, dynamic v) =>
                  MapEntry<String, dynamic>(k.toString(), v),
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
        "/api/audit-logs",
        queryParameters: const <String, dynamic>{"limit": 200},
      );
    } catch (_) {}
    try {
      return await client.get("/api/audit-logs?limit=200");
    } catch (_) {}
    return client.get("/api/audit-logs");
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
    if (payload is List<dynamic>) return payload;
    if (payload is Map) {
      final Object? cand =
          payload["items"] ??
          payload["data"] ??
          payload["logs"] ??
          payload["audit_logs"] ??
          payload["results"];
      if (cand is List<dynamic>) return cand;
    }
    return const <dynamic>[];
  }

  Future<List<SmartTripTicket>> loadTicketsFromApi() async {
    final dynamic raw = await apiClient.get<dynamic>(
      "/bookings",
      queryParameters: const <String, dynamic>{"page": 1, "page_size": 50},
    );
    final Object? decoded = raw is String ? jsonDecode(raw) : raw;
    final List<dynamic> rows;
    if (decoded is List<dynamic>) {
      rows = decoded;
    } else if (decoded is Map) {
      final Object? cand =
          decoded["items"] ?? decoded["data"] ?? decoded["tickets"];
      rows = cand is List ? cand : const <dynamic>[];
    } else {
      rows = const <dynamic>[];
    }
    final List<SmartTripTicket> out = <SmartTripTicket>[];
    for (final dynamic item in rows) {
      if (item is Map<String, dynamic>) {
        out.add(SmartTripTicket.fromJson(item));
      } else if (item is Map) {
        out.add(
          SmartTripTicket.fromJson(
            item.map<String, dynamic>(
              (dynamic k, dynamic v) =>
                  MapEntry<String, dynamic>(k.toString(), v),
            ),
          ),
        );
      }
    }
    return List<SmartTripTicket>.unmodifiable(out);
  }

  Future<void> logout() async {
    await authService.logout();
  }

  void clearApiAuthentication() {
    apiClient.clearAccessToken();
  }
}
