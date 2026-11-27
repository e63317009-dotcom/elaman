import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Android emulator:
/// https://smarttrip-ethiopia-api.onrender.com/api/v1
///
/// Physical Android device:
/// http://192.168.137.128:8001/api/v1
///
/// Configure another URL using:
/// flutter run --dart-define=API_BASE_URL=http://192.168.137.128:8001/api/v1
class ApiClient {
  ApiClient({
    String? baseUrl,
    Duration connectTimeout = const Duration(seconds: 15),
    Duration receiveTimeout = const Duration(seconds: 30),
    Duration sendTimeout = const Duration(seconds: 30),
    Map<String, dynamic>? defaultHeaders,
  }) {
    final configuredBaseUrl =
        baseUrl ??
        const String.fromEnvironment(
          'API_BASE_URL',
          defaultValue: 'https://smarttrip-ethiopia-api.onrender.com/api/v1',
        );

    _dio = Dio(
      BaseOptions(
        baseUrl: _normalizeBaseUrl(configuredBaseUrl),
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        sendTimeout: sendTimeout,
        responseType: ResponseType.json,
        contentType: Headers.jsonContentType,
        headers: <String, dynamic>{
          Headers.acceptHeader: Headers.jsonContentType,
          ...?defaultHeaders,
        },
        followRedirects: true,
        receiveDataWhenStatusError: true,
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final token = _accessToken;

          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }

          if (kDebugMode) {
            debugPrint('[SmartTrip API] ${options.method}${options.path}');
          }

          handler.next(options);
        },
        onResponse: (response, handler) {
          if (kDebugMode) {
            debugPrint(
              '[SmartTrip API] ${response.statusCode} '
              '${response.requestOptions.method} '
              '${response.requestOptions.path}',
            );
          }

          handler.next(response);
        },
        onError: (error, handler) {
          if (kDebugMode) {
            debugPrint(
              '[SmartTrip API] Request failed: '
              '${error.requestOptions.method} '
              '${error.requestOptions.path} '
              '(status: ${error.response?.statusCode ?? 'unavailable'})',
            );
          }

          handler.next(error);
        },
      ),
    );
  }

  late final Dio _dio;
  String? _accessToken;

  /// Returns the configured API base URL.
  String get baseUrl => _dio.options.baseUrl;

  /// Indicates whether an access token is available on this client.
  bool get hasAccessToken => _accessToken != null && _accessToken!.isNotEmpty;

  /// Stores an access token for authenticated requests.
  void setAccessToken(String token) {
    final normalizedToken = token.trim();
    _accessToken = normalizedToken.isEmpty ? null : normalizedToken;
  }

  /// Clears the current access token.
  void clearAccessToken() {
    _accessToken = null;
  }

  Future<T> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      'GET',
      path,
      queryParameters: queryParameters,
      headers: headers,
      options: options,
      cancelToken: cancelToken,
    );
  }

  Future<T> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      'POST',
      path,
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      options: options,
      cancelToken: cancelToken,
    );
  }

  Future<T> put<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      'PUT',
      path,
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      options: options,
      cancelToken: cancelToken,
    );
  }

  Future<T> patch<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      'PATCH',
      path,
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      options: options,
      cancelToken: cancelToken,
    );
  }

  Future<T> delete<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Options? options,
    CancelToken? cancelToken,
  }) {
    return _request<T>(
      'DELETE',
      path,
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      options: options,
      cancelToken: cancelToken,
    );
  }

  Future<T> _request<T>(
    String method,
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.request<dynamic>(
        _normalizePath(path),
        data: data,
        queryParameters: queryParameters,
        options: _mergeOptions(options, headers).copyWith(method: method),
        cancelToken: cancelToken,
      );

      final responseData = response.data;

      if (responseData == null) {
        if (null is T) {
          return null as T;
        }

        throw ApiException(
          message: 'The server returned an empty response.',
          statusCode: response.statusCode,
        );
      }

      if (responseData is T) {
        return responseData;
      }

      if (responseData is Map && T == Map<String, dynamic>) {
        return Map<String, dynamic>.from(responseData) as T;
      }

      throw ApiException(
        message: 'The server response has an unexpected data type.',
        statusCode: response.statusCode,
        data: responseData,
      );
    } on ApiException {
      rethrow;
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    } catch (error) {
      throw ApiException(
        message: 'An unexpected error occurred while contacting the server.',
        cause: error,
      );
    }
  }

  Options _mergeOptions(Options? options, Map<String, dynamic>? headers) {
    final mergedHeaders = <String, dynamic>{...?options?.headers, ...?headers};

    if (options == null) {
      return Options(headers: mergedHeaders);
    }

    return options.copyWith(headers: mergedHeaders);
  }

  String _normalizePath(String path) {
    final normalizedPath = path.trim().replaceFirst(RegExp(r'^/+'), '');

    if (normalizedPath.isEmpty) {
      throw ArgumentError.value(
        path,
        'path',
        'API request path cannot be empty.',
      );
    }

    return normalizedPath;
  }

  String _normalizeBaseUrl(String value) {
    final normalizedValue = value.trim();

    if (normalizedValue.isEmpty) {
      throw ArgumentError.value(
        value,
        'baseUrl',
        'API base URL cannot be empty.',
      );
    }

    final uri = Uri.tryParse(normalizedValue);

    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ArgumentError.value(
        value,
        'baseUrl',
        'Provide a valid HTTP or HTTPS API URL.',
      );
    }

    return normalizedValue.endsWith('/')
        ? normalizedValue
        : '$normalizedValue/';
  }

  /// Closes the HTTP client.
  void close({bool force = false}) {
    _dio.close(force: force);
  }
}

/// Standardized API exception for network and server errors.
class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.data,
    this.cause,
    this.isNetworkError = false,
    this.isTimeout = false,
    this.isCancelled = false,
  });

  final String message;
  final int? statusCode;
  final dynamic data;
  final Object? cause;
  final bool isNetworkError;
  final bool isTimeout;
  final bool isCancelled;

  factory ApiException.fromDio(DioException error) {
    final statusCode = error.response?.statusCode;
    final responseData = error.response?.data;

    return ApiException(
      message:
          _extractServerMessage(responseData) ??
          _messageFor(error.type, statusCode),
      statusCode: statusCode,
      data: responseData,
      cause: error,
      isNetworkError: _isNetworkFailure(error.type),
      isTimeout: _isTimeoutFailure(error.type),
      isCancelled: error.type == DioExceptionType.cancel,
    );
  }

  static String? _extractServerMessage(dynamic responseData) {
    if (responseData is! Map) {
      return null;
    }

    final detail = responseData['detail'];

    if (detail is String && detail.trim().isNotEmpty) {
      return detail.trim();
    }

    if (detail is List) {
      final messages = detail
          .map(_formatValidationError)
          .where((message) => message.isNotEmpty)
          .toList();

      if (messages.isNotEmpty) {
        return messages.join('; ');
      }
    }

    if (detail is Map) {
      final message = detail['message'] ?? detail['msg'];

      if (message is String && message.trim().isNotEmpty) {
        return message.trim();
      }
    }

    for (final key in const ['message', 'error']) {
      final value = responseData[key];

      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
    }

    return null;
  }

  static String _formatValidationError(dynamic error) {
    if (error is String) {
      return error;
    }

    if (error is Map) {
      final location = error['loc'];
      final message = error['msg'];

      if (message is String && location is List) {
        return '${location.join('.')} :$message';
      }

      if (message is String) {
        return message;
      }
    }

    return error.toString();
  }

  static String _messageFor(DioExceptionType type, int? statusCode) {
    if (statusCode != null) {
      switch (statusCode) {
        case 400:
          return 'The request is invalid. Check the submitted information.';
        case 401:
          return 'Authentication is required. Please sign in again.';
        case 403:
          return 'You do not have permission to perform this action.';
        case 404:
          return 'The requested resource was not found.';
        case 409:
          return 'The request conflicts with the current server data.';
        case 422:
          return 'Some submitted information is invalid.';
        case 429:
          return 'Too many requests. Please wait and try again.';
        case 500:
        case 501:
        case 502:
        case 503:
        case 504:
          return 'The server encountered a problem. Please try again later.';
      }
    }

    switch (type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return 'The request timed out. Check your connection and try again.';

      case DioExceptionType.connectionError:
        return 'Could not connect to the server. Check your network and API URL.';

      case DioExceptionType.badCertificate:
        return 'The server security certificate could not be verified.';

      case DioExceptionType.cancel:
        return 'The request was cancelled.';

      case DioExceptionType.badResponse:
        return 'The server returned an unsuccessful response.';

      case DioExceptionType.unknown:
        return 'A network or unexpected error occurred. Please try again.';
    }
  }

  static bool _isNetworkFailure(DioExceptionType type) {
    return type == DioExceptionType.connectionError ||
        type == DioExceptionType.unknown;
  }

  static bool _isTimeoutFailure(DioExceptionType type) {
    return type == DioExceptionType.connectionTimeout ||
        type == DioExceptionType.sendTimeout ||
        type == DioExceptionType.receiveTimeout ||
        type == DioExceptionType.transformTimeout;
  }

  @override
  String toString() {
    if (statusCode != null) {
      return 'ApiException($statusCode):$message';
    }

    return 'ApiException: $message';
  }
}
