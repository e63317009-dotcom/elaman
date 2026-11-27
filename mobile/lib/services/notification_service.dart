// ============================================================================
// SmartTrip Ethiopia
// File: lib/services/notification_service.dart
//
// Production-oriented notification and push messaging service.
//
// Responsibilities:
//   - Fetch user notifications from backend
//   - Mark notifications as read
//   - Register device push tokens (FCM / APNs)
//   - Error normalization and request validation
//
// Backend: FastAPI + PostgreSQL
// HTTP: Dio through SmartTrip ApiClient
// ============================================================================

import 'dart:async';
import '../core/api_client.dart';

// ============================================================================
// NOTIFICATION EXCEPTIONS
// ============================================================================

class NotificationException implements Exception {
  const NotificationException({
    required this.message,
    this.code,
    this.statusCode,
    this.requestId,
  });

  final String message;
  final String? code;
  final int? statusCode;
  final String? requestId;

  @override
  String toString() => message;
}

// ============================================================================
// NOTIFICATION MODEL
// ============================================================================

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
    this.type,
    this.data,
  });

  final String id;
  final String title;
  final String body;
  final bool isRead;
  final DateTime? createdAt;
  final String? type;
  final Map<String, dynamic>? data;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      isRead: json['is_read'] == true || json['read'] == true,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      type: json['type']?.toString(),
      data: json['data'] is Map
          ? Map<String, dynamic>.from(json['data'] as Map)
          : null,
    );
  }
}

// ============================================================================
// NOTIFICATION SERVICE
// ============================================================================

class NotificationService {
  NotificationService({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;
  bool _isClosed = false;

  /// Retrieves notifications for the authenticated user.
  ///
  /// Backend endpoint:
  /// GET /api/v1/notifications
  Future<List<AppNotification>> getNotifications() async {
    _ensureOpen();

    try {
      final response = await _apiClient.get('/notifications');
      final data = _normalizeResponse(response);

      if (data is List) {
        return data
            .map(
              (item) => AppNotification.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList();
      } else if (response is List) {
        return response
            .map(
              (item) => AppNotification.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList();
      }

      return [];
    } catch (error) {
      throw _normalizeError(error);
    }
  }

  /// Marks a specific notification as read.
  ///
  /// Backend endpoint:
  /// PATCH /api/v1/notifications/{notification_id}/read
  Future<void> markAsRead(String notificationId) async {
    _ensureOpen();
    _validateIdentifier(notificationId, 'notificationId');

    try {
      await _apiClient.patch('/notifications/$notificationId/read');
    } catch (error) {
      throw _normalizeError(error);
    }
  }

  /// Registers or updates device push notification token.
  ///
  /// Backend endpoint:
  /// POST /api/v1/notifications/device-token
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
  }) async {
    _ensureOpen();

    if (token.trim().isEmpty) {
      throw const NotificationException(
        message: 'Device push token cannot be empty.',
        code: 'INVALID_PUSH_TOKEN',
      );
    }

    try {
      await _apiClient.post(
        '/notifications/device-token',
        data: {
          'token': token.trim(),
          'platform': platform.trim().toLowerCase(),
        },
      );
    } catch (error) {
      throw _normalizeError(error);
    }
  }

  // ==========================================================================
  // HELPERS & VALIDATION
  // ==========================================================================

  void _validateIdentifier(String value, String fieldName) {
    if (value.trim().isEmpty) {
      throw NotificationException(
        message: '$fieldName must not be empty.',
        code: 'INVALID_${fieldName.toUpperCase()}',
      );
    }
  }

  dynamic _normalizeResponse(dynamic response) {
    if (response is Map<String, dynamic>) {
      if (response.containsKey('data')) {
        return response['data'];
      }
      return response;
    }
    return response;
  }

  NotificationException _normalizeError(Object error) {
    if (error is NotificationException) return error;

    final dynamic apiError = error;
    int? statusCode;
    String? code;
    String? requestId;
    String? message;

    try {
      final dynamic response = apiError.response;
      statusCode = response?.statusCode as int?;
      final dynamic body = response?.data;

      if (body is Map) {
        requestId = body['request_id']?.toString();
        final dynamic errorBody = body['error'];
        if (errorBody is Map) {
          code = errorBody['code']?.toString();
          message = errorBody['message']?.toString();
        } else {
          message = body['detail']?.toString();
        }
      }
    } catch (_) {}

    message ??= error.toString();
    if (message.startsWith('ApiException:')) {
      message = message.substring('ApiException:'.length).trim();
    }

    final friendlyMessage = switch (statusCode) {
      400 => message,
      401 => 'Your session has expired. Please log in again.',
      403 => 'You do not have permission to access notifications.',
      404 => 'The requested notification resource was not found.',
      422 => message,
      429 => 'Too many requests. Please try again later.',
      500 => 'The server encountered an error. Please try again later.',
      _ => message,
    };

    return NotificationException(
      message: friendlyMessage.isEmpty
          ? 'An unexpected notification error occurred.'
          : friendlyMessage,
      code: code,
      statusCode: statusCode,
      requestId: requestId,
    );
  }

  String errorMessage(Object error) {
    return _normalizeError(error).message;
  }

  void _ensureOpen() {
    if (_isClosed) {
      throw StateError('NotificationService has already been closed.');
    }
  }

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
  }
}
