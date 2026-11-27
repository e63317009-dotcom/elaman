import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

class AuthException implements Exception {
  final String message;
  final int? statusCode;
  final bool isCancelled;

  const AuthException(
    this.message, {
    this.statusCode,
    this.isCancelled = false,
  });

  @override
  String toString() =>
      'AuthException(message: $message, statusCode: $statusCode, isCancelled: $isCancelled)';
}

class GoogleAuthSession {
  final String accessToken;
  final String tokenType;
  final String email;
  final String fullName;
  final bool isNewUser;

  const GoogleAuthSession({
    required this.accessToken,
    required this.tokenType,
    required this.email,
    required this.fullName,
    this.isNewUser = false,
  });

  factory GoogleAuthSession.fromJson(Map<String, dynamic> json) {
    final token = json['access_token']?.toString().trim() ?? '';
    if (token.isEmpty) {
      throw const AuthException('Server did not return a valid access token.');
    }
    return GoogleAuthSession(
      accessToken: token,
      tokenType: json['token_type']?.toString() ?? 'bearer',
      email: json['email']?.toString() ?? '',
      fullName: json['full_name']?.toString() ?? json['name']?.toString() ?? '',
      isNewUser: json['is_new_user'] == true,
    );
  }
}

class GoogleAuthService {
  static const String defaultWebClientId =
      '21554118717-28ol0hjmt617l8p815nd4nucs2e2kcoa.apps.googleusercontent.com';
  static const String _accessTokenKey = 'smarttrip_access_token';

  final Dio _dio;
  final FlutterSecureStorage _storage;
  final GoogleSignIn _googleSignIn;
  final String _authEndpoint;

  GoogleAuthService({
    required String baseUrl,
    String webClientId = defaultWebClientId,
    String authEndpoint = '/auth/google',
    Dio? dio,
    FlutterSecureStorage? storage,
    GoogleSignIn? googleSignIn,
  }) : _authEndpoint = authEndpoint,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: _normalizeBaseUrl(baseUrl),
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 15),
               sendTimeout: const Duration(seconds: 15),
               headers: {
                 'Content-Type': 'application/json',
                 'Accept': 'application/json',
               },
             ),
           ),
       _storage =
           storage ??
           const FlutterSecureStorage(
           ),
       _googleSignIn =
           googleSignIn ??
           GoogleSignIn(
             serverClientId: webClientId,
             scopes: ['email', 'profile'],
           );

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  Future<GoogleAuthSession> signInWithGoogle({
    bool forceAccountPicker = true,
  }) async {
    try {
      if (forceAccountPicker) {
        try {
          await _googleSignIn.signOut();
        } catch (_) {}
      }

      final GoogleSignInAccount? account = await _googleSignIn.signIn();
      if (account == null) {
        throw const AuthException(
          'Google sign-in was cancelled.',
          isCancelled: true,
        );
      }

      final GoogleSignInAuthentication auth = await account.authentication;
      final String? idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthException(
          'Google ID token was missing. Verify Web Client ID and SHA-1 configuration.',
        );
      }

      final Response<dynamic> response = await _dio.post(
        _authEndpoint,
        data: {'id_token': idToken},
      );

      final Map<String, dynamic> payload = _extractMap(response.data);
      final session = GoogleAuthSession.fromJson(payload);

      await _storage.write(key: _accessTokenKey, value: session.accessToken);

      return session;
    } on AuthException {
      rethrow;
    } on DioException catch (e) {
      throw _mapDioError(e);
    } catch (e) {
      throw AuthException('Unexpected sign-in error: $e');
    }
  }

  static Map<String, dynamic> _extractMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    throw const AuthException('Malformed response from authentication server.');
  }

  static AuthException _mapDioError(DioException e) {
    final statusCode = e.response?.statusCode;
    final data = e.response?.data;
    String? serverDetail;
    if (data is Map && data['detail'] != null) {
      serverDetail = data['detail'].toString();
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return AuthException(
          serverDetail ?? 'Connection timed out while reaching the server.',
          statusCode: statusCode,
        );
      case DioExceptionType.connectionError:
        return AuthException(
          serverDetail ??
              'Unable to reach backend server. Check network and base URL.',
          statusCode: statusCode,
        );
      case DioExceptionType.badResponse:
        return AuthException(
          serverDetail ??
              'Authentication rejected by server (HTTP $statusCode).',
          statusCode: statusCode,
        );
      default:
        return AuthException(
          serverDetail ?? e.message ?? 'Network error during authentication.',
          statusCode: statusCode,
        );
    }
  }

  Future<String?> getAccessToken() async {
    final token = await _storage.read(key: _accessTokenKey);
    if (token == null || token.trim().isEmpty) return null;
    return token;
  }

  Future<void> signOut() async {
    try {
      await _googleSignIn.disconnect();
    } catch (_) {
      try {
        await _googleSignIn.signOut();
      } catch (_) {}
    }
    await _storage.delete(key: _accessTokenKey);
  }
}
