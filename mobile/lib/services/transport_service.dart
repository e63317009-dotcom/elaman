import 'package:dio/dio.dart';

import '../core/api_client.dart';
import '../models/trip.dart';

/// API paths confirmed for the SmartTrip Ethiopia backend.
///
/// ApiClient already contains the `/api/v1` base URL.
/// Therefore, paths here must NOT include `/api/v1` again.
abstract final class TransportApiRoutes {
  static const String trips = 'trips';

  static String tripById(String tripId) {
    return '$trips/${Uri.encodeComponent(tripId)}';
  }
}

/// Standard paginated response used by transport-related screens.
class TransportPage<T> {
  const TransportPage({
    required this.items,
    required this.page,
    required this.pageSize,
    this.total,
    this.hasNextPage,
  });

  final List<T> items;
  final int page;
  final int pageSize;
  final int? total;
  final bool? hasNextPage;

  bool get isEmpty => items.isEmpty;

  bool get isNotEmpty => items.isNotEmpty;

  int get itemCount => items.length;

  bool get hasMore {
    if (hasNextPage != null) {
      return hasNextPage!;
    }

    if (total != null) {
      return page * pageSize < total!;
    }

    return items.length >= pageSize;
  }
}

/// Backward-compatible alias for trip pagination.
typedef TripPage = TransportPage<Trip>;

/// A normalized exception for transport API operations.
class TransportServiceException implements Exception {
  const TransportServiceException({
    required this.message,
    this.statusCode,
    this.code,
    this.cause,
    this.isNetworkError = false,
    this.isAuthenticationError = false,
    this.isNotFound = false,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final Object? cause;

  final bool isNetworkError;
  final bool isAuthenticationError;
  final bool isNotFound;

  @override
  String toString() {
    final status = statusCode == null ? '' : ' (HTTP $statusCode)';
    return 'TransportServiceException: $message$status';
  }
}

/// Production-oriented transport and trip API service.
///
/// Responsibilities:
/// - Retrieve paginated trips.
/// - Retrieve a single trip.
/// - Validate request parameters.
/// - Parse common paginated API response formats.
/// - Normalize network and server errors.
/// - Keep API paths centralized.
///
/// This service does not create bookings or process payments.
/// Those operations belong in their respective services.
class TransportService {
  TransportService({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  static const int defaultPage = 1;
  static const int defaultPageSize = 20;
  static const int maximumPageSize = 100;

  /// Retrieves a paginated list of trips.
  ///
  /// Expected backend path:
  /// GET /api/v1/trips
  ///
  /// Common response formats supported:
  ///
  /// {
  ///   "items": [...],
  ///   "pagination": {
  ///     "page": 1,
  ///     "page_size": 20,
  ///     "total": 100
  ///   }
  /// }
  ///
  /// Also supports:
  /// - A direct JSON list.
  /// - An `items`, `results`, `trips`, or `data` list.
  /// - Pagination metadata at the response root.
  Future<TripPage> getTrips({
    int page = defaultPage,
    int pageSize = defaultPageSize,
    Map<String, dynamic>? filters,
    CancelToken? cancelToken,
  }) async {
    _validatePagination(page: page, pageSize: pageSize);

    final queryParameters = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
    };

    if (filters != null) {
      for (final entry in filters.entries) {
        final key = entry.key.trim();

        if (key.isEmpty || entry.value == null) {
          continue;
        }

        queryParameters[key] = entry.value;
      }
    }

    try {
      final response = await _apiClient.get<dynamic>(
        TransportApiRoutes.trips,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );

      return _parseTripPage(
        response.data,
        requestedPage: page,
        requestedPageSize: pageSize,
      );
    } on DioException catch (error) {
      throw _mapDioException(error);
    } on TransportServiceException {
      rethrow;
    } on FormatException catch (error) {
      throw TransportServiceException(
        message: 'The server returned an invalid trips response.',
        cause: error,
      );
    } catch (error) {
      throw TransportServiceException(
        message: 'Unable to retrieve trips.',
        cause: error,
      );
    }
  }

  /// Retrieves one trip by its backend ID.
  ///
  /// Expected backend path:
  /// GET /api/v1/trips/{trip_id}
  Future<Trip> getTripById(String tripId, {CancelToken? cancelToken}) async {
    final normalizedId = tripId.trim();

    if (normalizedId.isEmpty) {
      throw const TransportServiceException(
        message: 'Trip ID cannot be empty.',
      );
    }

    try {
      final response = await _apiClient.get<dynamic>(
        TransportApiRoutes.tripById(normalizedId),
        cancelToken: cancelToken,
      );

      final json = _unwrapTripResponse(response.data);

      return Trip.fromJson(json);
    } on DioException catch (error) {
      throw _mapDioException(error);
    } on TransportServiceException {
      rethrow;
    } on FormatException catch (error) {
      throw TransportServiceException(
        message: 'The server returned invalid trip details.',
        cause: error,
      );
    } catch (error) {
      throw TransportServiceException(
        message: 'Unable to retrieve trip details.',
        cause: error,
      );
    }
  }

  /// Alternative method name for screens that use getTrip().
  Future<Trip> getTrip(String tripId, {CancelToken? cancelToken}) {
    return getTripById(tripId, cancelToken: cancelToken);
  }

  /// Retrieves the next page of trips.
  ///
  /// This helper preserves the caller's filters.
  Future<TripPage> getNextPage({
    required int currentPage,
    int pageSize = defaultPageSize,
    Map<String, dynamic>? filters,
    CancelToken? cancelToken,
  }) {
    if (currentPage < 1) {
      throw const TransportServiceException(
        message: 'Current page must be greater than zero.',
      );
    }

    return getTrips(
      page: currentPage + 1,
      pageSize: pageSize,
      filters: filters,
      cancelToken: cancelToken,
    );
  }

  /// Parses the trips response returned by the backend.
  TripPage _parseTripPage(
    dynamic payload, {
    required int requestedPage,
    required int requestedPageSize,
  }) {
    final root = _asMap(payload);

    dynamic rawItems;
    Map<String, dynamic> pagination = <String, dynamic>{};

    if (payload is List) {
      rawItems = payload;
    } else if (root != null) {
      pagination = _asMap(root['pagination']) ?? <String, dynamic>{};

      rawItems =
          root['items'] ?? root['results'] ?? root['trips'] ?? root['data'];

      // Some APIs return:
      // { "data": { "items": [...], "pagination": {...} } }
      final nested = _asMap(rawItems);

      if (nested != null) {
        pagination = _asMap(nested['pagination']) ?? pagination;

        rawItems =
            nested['items'] ??
            nested['results'] ??
            nested['trips'] ??
            nested['data'];
      }
    }

    if (rawItems is! List) {
      throw const FormatException(
        'Trips response does not contain a valid list.',
      );
    }

    final trips = <Trip>[];

    for (var index = 0; index < rawItems.length; index++) {
      final item = rawItems[index];
      final json = _asMap(item);

      if (json == null) {
        throw FormatException('Invalid trip item at response index $index.');
      }

      try {
        trips.add(Trip.fromJson(json));
      } catch (error) {
        throw FormatException(
          'Unable to parse trip at response index $index: $error',
        );
      }
    }

    final page =
        _readInt(
          pagination['page'] ??
              pagination['current_page'] ??
              root?['page'] ??
              root?['current_page'],
        ) ??
        requestedPage;

    final pageSize =
        _readInt(
          pagination['page_size'] ??
              pagination['per_page'] ??
              pagination['limit'] ??
              root?['page_size'] ??
              root?['per_page'] ??
              root?['limit'],
        ) ??
        requestedPageSize;

    final total = _readInt(
      pagination['total'] ??
          pagination['total_count'] ??
          pagination['count'] ??
          root?['total'] ??
          root?['total_count'] ??
          root?['count'],
    );

    final explicitHasNext = _readBool(
      pagination['has_next'] ??
          pagination['has_next_page'] ??
          root?['has_next'] ??
          root?['has_next_page'],
    );

    return TripPage(
      items: List<Trip>.unmodifiable(trips),
      page: page,
      pageSize: pageSize,
      total: total,
      hasNextPage: explicitHasNext,
    );
  }

  /// Extracts the trip JSON object from common API response envelopes.
  Map<String, dynamic> _unwrapTripResponse(dynamic payload) {
    final root = _asMap(payload);

    if (root == null) {
      throw const FormatException('Trip response must be a JSON object.');
    }

    dynamic candidate = root['trip'] ?? root['data'] ?? root;

    // Also support { "data": { "trip": {...} } }.
    final nested = _asMap(candidate);

    if (nested != null && nested['trip'] != null) {
      candidate = nested['trip'];
    }

    final result = _asMap(candidate);

    if (result == null) {
      throw const FormatException(
        'Trip details were not found in the API response.',
      );
    }

    return result;
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    if (value is Map) {
      return value.map<String, dynamic>(
        (key, value) => MapEntry(key.toString(), value),
      );
    }

    return null;
  }

  int? _readInt(dynamic value) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    if (value is String) {
      return int.tryParse(value.trim());
    }

    return null;
  }

  bool? _readBool(dynamic value) {
    if (value is bool) {
      return value;
    }

    if (value is num) {
      if (value == 1) return true;
      if (value == 0) return false;
    }

    if (value is String) {
      switch (value.trim().toLowerCase()) {
        case 'true':
        case '1':
        case 'yes':
          return true;

        case 'false':
        case '0':
        case 'no':
          return false;
      }
    }

    return null;
  }

  void _validatePagination({required int page, required int pageSize}) {
    if (page < 1) {
      throw const TransportServiceException(
        message: 'Page must be greater than or equal to 1.',
      );
    }

    if (pageSize < 1 || pageSize > maximumPageSize) {
      throw const TransportServiceException(
        message: 'Page size must be between 1 and 100.',
      );
    }
  }

  TransportServiceException _mapDioException(DioException error) {
    final statusCode = error.response?.statusCode;
    final serverMessage = _extractServerMessage(error.response?.data);

    if (error.type == DioExceptionType.cancel) {
      return TransportServiceException(
        message: 'The transport request was cancelled.',
        cause: error,
      );
    }

    if (statusCode == 401 || statusCode == 403) {
      return TransportServiceException(
        message:
            serverMessage ??
            'You are not authorized to access this transport information.',
        statusCode: statusCode,
        code: 'AUTHORIZATION_ERROR',
        cause: error,
        isAuthenticationError: true,
      );
    }

    if (statusCode == 404) {
      return TransportServiceException(
        message: serverMessage ?? 'The requested trip was not found.',
        statusCode: statusCode,
        code: 'NOT_FOUND',
        cause: error,
        isNotFound: true,
      );
    }

    if (statusCode == 400 || statusCode == 422) {
      return TransportServiceException(
        message: serverMessage ?? 'The server rejected the transport request.',
        statusCode: statusCode,
        code: 'VALIDATION_ERROR',
        cause: error,
      );
    }

    if (statusCode != null && statusCode >= 500) {
      return TransportServiceException(
        message: 'The transport server is temporarily unavailable.',
        statusCode: statusCode,
        code: 'SERVER_ERROR',
        cause: error,
      );
    }

    final isNetworkError =
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError;

    if (isNetworkError) {
      return TransportServiceException(
        message:
            'Unable to connect to SmartTrip. Check your network connection and try again.',
        statusCode: statusCode,
        code: 'NETWORK_ERROR',
        cause: error,
        isNetworkError: true,
      );
    }

    return TransportServiceException(
      message: serverMessage ?? 'A transport API request failed.',
      statusCode: statusCode,
      code: 'API_ERROR',
      cause: error,
    );
  }

  String? _extractServerMessage(dynamic data) {
    final json = _asMap(data);

    if (json == null) {
      if (data is String && data.trim().isNotEmpty) {
        return data.trim();
      }

      return null;
    }

    final detail = json['detail'];
    final message = json['message'];
    final error = json['error'];

    if (detail is String && detail.trim().isNotEmpty) {
      return detail.trim();
    }

    if (message is String && message.trim().isNotEmpty) {
      return message.trim();
    }

    if (error is String && error.trim().isNotEmpty) {
      return error.trim();
    }

    // FastAPI validation errors commonly return a list in "detail".
    if (detail is List && detail.isNotEmpty) {
      final first = _asMap(detail.first);

      if (first != null && first['msg'] is String) {
        return first['msg'] as String;
      }
    }

    return null;
  }
}
