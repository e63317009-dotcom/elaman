import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/api_client.dart';

typedef AuthJsonMap = Map<String, dynamic>;

abstract final class _AuthStorageKeys {
  static const String accessToken = 'smarttrip_access_token';
  static const String refreshToken = 'smarttrip_refresh_token';
  static const String tokenType = 'smarttrip_token_type';
  static const String expiresIn = 'smarttrip_token_expires_in';
}

/// Domain-specific authentication exception carrying user-safe messaging
/// and diagnostic metadata from the API or local session layer.
class AuthException implements Exception {
  const AuthException({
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

/// Production authentication service managing registration, login,
/// session restoration, secure token persistence, reactive state updates,
/// and sign-out for SmartTrip Ethiopia.
class AuthService extends ChangeNotifier {
  AuthService({ApiClient? apiClient, FlutterSecureStorage? secureStorage})
    : _apiClient = apiClient ?? ApiClient(),
      _secureStorage = secureStorage ?? _defaultSecureStorage;

  final ApiClient _apiClient;
  final FlutterSecureStorage _secureStorage;

  static const FlutterSecureStorage _defaultSecureStorage =
      FlutterSecureStorage();

  static final RegExp _emailPattern = RegExp(
    r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$',
  );
  static final RegExp _phoneStripPattern = RegExp(r'[\s()+-]');
  static final RegExp _phoneCleanPattern = RegExp(r'[\s\-()]');

  bool _isClosed = false;
  bool _isAuthenticated = false;
  AuthJsonMap? _currentUser;
  Future<AuthJsonMap>? _inFlightLogin;

  bool get isAuthenticated => _isAuthenticated;

  AuthJsonMap? get currentUser {
    final AuthJsonMap? user = _currentUser;
    if (user == null) return null;
    return AuthJsonMap.unmodifiable(user);
  }

  String _normalizePhone(String input) {
    final String cleaned = input.trim().replaceAll(_phoneCleanPattern, '');
    if (cleaned.startsWith('+251') && cleaned.length == 13) {
      return cleaned;
    }
    if (cleaned.startsWith('251') && cleaned.length == 12) {
      return '+$cleaned';
    }
    if (cleaned.startsWith('0') && cleaned.length == 10) {
      return '+251${cleaned.substring(1)}';
    }
    return cleaned;
  }

  Future<AuthJsonMap> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    String? role,
  }) async {
    _ensureOpen();

    final String cleanName = fullName.trim();
    final String cleanEmail = email.trim().toLowerCase();
    final String cleanPhone = _normalizePhone(phone);
    final String? cleanRole = role?.trim().toLowerCase();

    _validateFullName(cleanName);
    _validateEmail(cleanEmail);
    _validatePhone(cleanPhone);
    _validatePassword(password);

    try {
      final dynamic response = await _apiClient.post(
        '/auth/register',
        data: <String, dynamic>{
          'full_name': cleanName,
          'email': cleanEmail,
          'phone': cleanPhone,
          'password': password,
          if (cleanRole != null && cleanRole.isNotEmpty) 'role': cleanRole,
        },
      );

      final AuthJsonMap data = _normalizeResponse(response);

      if (_hasAccessToken(data)) {
        await _saveAuthentication(data);
        final AuthJsonMap? user = _extractUser(data);
        if (user != null) {
          _currentUser = user;
        }
        _setAuthenticatedState(authenticated: true, user: _currentUser);
      }

      return data;
    } catch (error) {
      throw _normalizeError(error);
    }
  }

  Future<AuthJsonMap> login(String identifierInput, String password) {
    _ensureOpen();

    final Future<AuthJsonMap>? existing = _inFlightLogin;
    if (existing != null) {
      return existing;
    }

    final Future<AuthJsonMap> future = _performLogin(identifierInput, password);
    _inFlightLogin = future;

    return future.whenComplete(() {
      if (identical(_inFlightLogin, future)) {
        _inFlightLogin = null;
      }
    });
  }

  Future<AuthJsonMap> _performLogin(
    String identifierInput,
    String password,
  ) async {
    final String identifier = identifierInput.trim();

    if (identifier.isEmpty) {
      throw const AuthException(
        message: 'Please enter your email or phone number.',
        code: 'INVALID_IDENTIFIER',
      );
    }

    if (password.isEmpty) {
      throw const AuthException(
        message: 'Please enter your password.',
        code: 'INVALID_PASSWORD',
      );
    }

    final bool isEmail = identifier.contains('@');
    final String normalizedIdentifier = isEmail
        ? identifier.toLowerCase()
        : _normalizePhone(identifier);

    try {
      final dynamic response = await _apiClient.post(
        '/auth/login',
        data: <String, dynamic>{
          if (isEmail)
            'email': normalizedIdentifier
          else
            'phone': normalizedIdentifier,
          'password': password,
        },
      );

      final AuthJsonMap data = _normalizeResponse(response);

      await _saveAuthentication(data);

      AuthJsonMap? user = _extractUser(data);
      if (user == null) {
        try {
          user = await getCurrentUser();
        } catch (error) {
          debugPrint('[SmartTrip Auth] Profile retrieval failed: $error');
        }
      }

      _setAuthenticatedState(authenticated: true, user: user ?? _currentUser);

      return <String, dynamic>{
        ...data,
        if (_currentUser != null) 'user': _currentUser,
        'authenticated': true,
      };
    } catch (error) {
      throw _normalizeError(error);
    }
  }

  Future<AuthJsonMap> getCurrentUser() async {
    _ensureOpen();

    try {
      final String? token = await getAccessToken();

      if (token == null || token.isEmpty) {
        throw const AuthException(
          message: 'Your session has expired. Please log in again.',
          code: 'NO_ACCESS_TOKEN',
          statusCode: 401,
        );
      }

      _apiClient.setAccessToken(token);

      final dynamic response = await _apiClient.get('/auth/me');
      final AuthJsonMap data = _normalizeResponse(response);

      final AuthJsonMap userData = _extractUser(data) ?? data;
      _setAuthenticatedState(authenticated: true, user: userData);

      return AuthJsonMap.from(userData);
    } catch (error) {
      final AuthException exception = _normalizeError(error);

      if (exception.statusCode == 401) {
        await _clearAuthentication();
      }

      throw exception;
    }
  }

  Future<bool> restoreSession() async {
    _ensureOpen();

    try {
      final String? token = await getAccessToken();

      if (token == null || token.isEmpty) {
        _setAuthenticatedState(authenticated: false, user: null);
        return false;
      }

      _apiClient.setAccessToken(token);
      await getCurrentUser();
      return true;
    } catch (error) {
      debugPrint('[SmartTrip Auth] Session restoration failed: $error');

      final AuthException exception = _normalizeError(error);

      if (exception.statusCode == 401) {
        await _clearAuthentication();
      }

      return false;
    }
  }

  Future<void> _saveAuthentication(AuthJsonMap response) async {
    final dynamic accessToken = response['access_token'];

    if (accessToken is! String || accessToken.trim().isEmpty) {
      throw const AuthException(
        message: 'The server did not return a valid access token.',
        code: 'MISSING_ACCESS_TOKEN',
      );
    }

    final String cleanToken = accessToken.trim();
    final dynamic refreshToken = response['refresh_token'];
    final String tokenType = (response['token_type'] ?? 'bearer').toString();
    final dynamic expiresIn = response['expires_in'];

    try {
      await _secureStorage.write(
        key: _AuthStorageKeys.accessToken,
        value: cleanToken,
      );

      if (refreshToken is String && refreshToken.trim().isNotEmpty) {
        await _secureStorage.write(
          key: _AuthStorageKeys.refreshToken,
          value: refreshToken.trim(),
        );
      }

      await _secureStorage.write(
        key: _AuthStorageKeys.tokenType,
        value: tokenType,
      );

      if (expiresIn != null) {
        await _secureStorage.write(
          key: _AuthStorageKeys.expiresIn,
          value: expiresIn.toString(),
        );
      }

      _apiClient.setAccessToken(cleanToken);
      _isAuthenticated = true;
    } catch (error) {
      try {
        await _clearAuthentication();
      } catch (clearError) {
        debugPrint('[SmartTrip Auth] Token cleanup failed: $clearError');
      }

      debugPrint('[SmartTrip Auth] Secure token storage failed: $error');

      throw const AuthException(
        message: 'Unable to securely save your login session.',
        code: 'TOKEN_STORAGE_ERROR',
      );
    }
  }

  void _setAuthenticatedState({
    required bool authenticated,
    required AuthJsonMap? user,
  }) {
    _isAuthenticated = authenticated;
    if (user != null) {
      _currentUser = AuthJsonMap.from(user);
    } else if (!authenticated) {
      _currentUser = null;
    }
    if (!_isClosed) {
      notifyListeners();
    }
  }

  Future<String?> getAccessToken() async {
    _ensureOpen();
    return _secureStorage.read(key: _AuthStorageKeys.accessToken);
  }

  Future<String?> getRefreshToken() async {
    _ensureOpen();
    return _secureStorage.read(key: _AuthStorageKeys.refreshToken);
  }

  Future<String?> getTokenType() async {
    _ensureOpen();
    return _secureStorage.read(key: _AuthStorageKeys.tokenType);
  }

  Future<AuthJsonMap> forgotPassword(String email) async {
    _ensureOpen();

    final String cleanEmail = email.trim().toLowerCase();
    _validateEmail(cleanEmail);

    try {
      final dynamic response = await _apiClient.post(
        '/auth/forgot-password',
        data: <String, dynamic>{'email': cleanEmail},
      );

      return _normalizeResponse(response);
    } catch (error) {
      throw _normalizeError(error);
    }
  }

  Future<void> logout() async {
    _ensureOpen();
    await _clearAuthentication();
  }

  Future<void> _clearAuthentication() async {
    try {
      await Future.wait<void>(<Future<void>>[
        _secureStorage.delete(key: _AuthStorageKeys.accessToken),
        _secureStorage.delete(key: _AuthStorageKeys.refreshToken),
        _secureStorage.delete(key: _AuthStorageKeys.tokenType),
        _secureStorage.delete(key: _AuthStorageKeys.expiresIn),
      ]);
    } finally {
      _apiClient.clearAccessToken();
      _setAuthenticatedState(authenticated: false, user: null);
    }
  }

  Future<bool> hasValidSession() async {
    _ensureOpen();

    try {
      final String? token = await getAccessToken();
      return token != null && token.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  AuthJsonMap? _extractUser(AuthJsonMap payload) {
    final dynamic rawUser = payload['user'];
    if (rawUser is Map) {
      return AuthJsonMap.from(rawUser);
    }
    return null;
  }

  AuthJsonMap _normalizeResponse(dynamic response) {
    if (response is AuthJsonMap) {
      final dynamic data = response['data'];
      if (data is Map) {
        return AuthJsonMap.from(data);
      }
      return AuthJsonMap.from(response);
    }

    if (response is Map) {
      return AuthJsonMap.from(response);
    }

    throw const AuthException(
      message: 'The server returned an invalid response.',
      code: 'INVALID_SERVER_RESPONSE',
    );
  }

  bool _hasAccessToken(AuthJsonMap response) {
    final dynamic token = response['access_token'];
    return token is String && token.trim().isNotEmpty;
  }

  AuthException _normalizeError(Object error) {
    if (error is AuthException) {
      return error;
    }

    if (error is ApiException) {
      final int? statusCode = error.statusCode;
      String? code;
      String? requestId;
      String message = error.message;

      final dynamic body = error.data;
      if (body is Map) {
        requestId = body['request_id']?.toString();
        final dynamic errorBody = body['error'];
        if (errorBody is Map) {
          code = errorBody['code']?.toString();
          final dynamic nestedMsg = errorBody['message'];
          if (nestedMsg is String && nestedMsg.trim().isNotEmpty) {
            message = nestedMsg.trim();
          }
        }
      }

      final String friendlyMessage = switch (statusCode) {
        400 => message,
        401 => 'Invalid email, phone, or password.',
        403 => 'Your account does not have permission to perform this action.',
        404 => 'The requested authentication service was not found.',
        409 => 'An account with these details already exists.',
        422 => message,
        429 => 'Too many requests. Please try again later.',
        500 => 'The server encountered an error. Please try again later.',
        502 ||
        503 ||
        504 => 'The authentication service is temporarily unavailable.',
        _ => message,
      };

      return AuthException(
        message: friendlyMessage.isEmpty
            ? 'An unexpected authentication error occurred.'
            : friendlyMessage,
        code: code,
        statusCode: statusCode,
        requestId: requestId,
      );
    }

    String message = error.toString();
    if (message.startsWith('ApiException:')) {
      message = message.substring('ApiException:'.length).trim();
    }

    return AuthException(
      message: message.isEmpty
          ? 'An unexpected authentication error occurred.'
          : message,
    );
  }

  String errorMessage(Object error) {
    return _normalizeError(error).message;
  }

  void _validateFullName(String value) {
    final String name = value.trim();
    if (name.isEmpty || name.length < 2) {
      throw const AuthException(
        message: 'Please enter your full name.',
        code: 'INVALID_FULL_NAME',
      );
    }
  }

  void _validateEmail(String value) {
    final String email = value.trim();
    if (!_emailPattern.hasMatch(email)) {
      throw const AuthException(
        message: 'Please enter a valid email address.',
        code: 'INVALID_EMAIL',
      );
    }
  }

  void _validatePhone(String value) {
    final String phone = value.trim();
    final String digits = phone.replaceAll(_phoneStripPattern, '');
    if (digits.length < 9 || digits.length > 15) {
      throw const AuthException(
        message: 'Please enter a valid phone number.',
        code: 'INVALID_PHONE',
      );
    }
  }

  void _validatePassword(String value) {
    if (value.length < 8) {
      throw const AuthException(
        message: 'Password must contain at least 8 characters.',
        code: 'WEAK_PASSWORD',
      );
    }
  }

  void _ensureOpen() {
    if (_isClosed) {
      throw StateError('AuthService has already been closed.');
    }
  }

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    super.dispose();
  }

  @override
  void dispose() {
    if (_isClosed) return;
    _isClosed = true;
    super.dispose();
  }
}
