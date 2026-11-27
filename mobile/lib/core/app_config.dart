/// SmartTrip Ethiopia
/// Central application configuration.
///
/// Supports development, testing, staging, and production builds.
///
/// Development:
/// flutter run --dart-define=APP_ENV=development
///
/// Override the backend URL:
/// flutter run --dart-define=APP_ENV=development --dart-define=API_BASE_URL=https://smarttrip-ethiopia-api.onrender.com/api/v1
///
/// Production:
/// flutter build apk --release --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://api.example.com/api/v1
///
/// SECURITY:
/// Never store database passwords, private keys, or server secrets here.
/// All authorization and payment security must also be enforced by the backend.

library;

class AppConfig {
  AppConfig._();

  // ---------------------------------------------------------------------------
  // 1. APPLICATION METADATA
  // ---------------------------------------------------------------------------

  static const String appName = 'SmartTrip Ethiopia';

  static const String appDescription =
      'Digital transportation, trip discovery, and booking platform for Ethiopia.';

  static const String appVersion = '1.0.0';

  static const String buildNumber = '1';

  static const String organizationName = 'SmartTrip Ethiopia';

  static const String defaultCurrency = 'ETB';

  static const String defaultLocale = 'en_ET';

  // ---------------------------------------------------------------------------
  // 2. ENVIRONMENT CONFIGURATION
  // ---------------------------------------------------------------------------

  /// Accepted values: development, testing, staging, production.
  static const String environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );

  static const List<String> supportedEnvironments = <String>[
    'development',
    'testing',
    'staging',
    'production',
  ];

  static bool get isDevelopment => environment == 'development';

  static bool get isTesting => environment == 'testing';

  static bool get isStaging => environment == 'staging';

  static bool get isProduction => environment == 'production';

  // ---------------------------------------------------------------------------
  // 3. BACKEND API CONFIGURATION
  // ---------------------------------------------------------------------------

  /// Development URL for the currently configured PC and Samsung phone.
  ///
  /// Change the IP when your PC's network address changes, or override it
  /// using --dart-define=API_BASE_URL=...
  ///
  /// Production must use HTTPS.
  static const String _defaultApiBaseUrl =
      'https://smarttrip-ethiopia-api.onrender.com/api/v1';

  static const String apiBaseUrlRaw = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: _defaultApiBaseUrl,
  );

  /// Validated API URI.
  static final Uri apiBaseUri = _parseApiBaseUrl(apiBaseUrlRaw);

  /// Use this value as Dio's BaseOptions.baseUrl.
  static final String apiBaseUrl = _removeTrailingSlashes(
    apiBaseUri.toString(),
  );

  static const String apiVersion = 'v1';

  static const String apiPrefix = '/api/v1';

  // ---------------------------------------------------------------------------
  // 4. NETWORK TIMEOUTS
  // ---------------------------------------------------------------------------

  static const Duration connectionTimeout = Duration(seconds: 15);

  static const Duration receiveTimeout = Duration(seconds: 20);

  static const Duration sendTimeout = Duration(seconds: 20);

  static const Duration requestTimeout = Duration(seconds: 30);

  // ---------------------------------------------------------------------------
  // 5. PAGINATION
  // ---------------------------------------------------------------------------

  static const int defaultPage = 1;

  static const int defaultPageSize = 20;

  static const int maximumPageSize = 100;

  // ---------------------------------------------------------------------------
  // 6. FEATURE FLAGS
  // ---------------------------------------------------------------------------

  /// Controls whether the client exposes trip search functionality.
  static const bool enableTripSearch = bool.fromEnvironment(
    'ENABLE_TRIP_SEARCH',
    defaultValue: true,
  );

  /// Controls whether the client exposes booking functionality.
  /// The backend must independently authorize every booking.
  static const bool enableOnlineBooking = bool.fromEnvironment(
    'ENABLE_ONLINE_BOOKING',
    defaultValue: true,
  );

  /// Keep disabled until a payment provider is configured and tested.
  static const bool enableElectronicPayments = bool.fromEnvironment(
    'ENABLE_ELECTRONIC_PAYMENTS',
    defaultValue: false,
  );

  /// Enable only after push notification infrastructure is configured.
  static const bool enablePushNotifications = bool.fromEnvironment(
    'ENABLE_PUSH_NOTIFICATIONS',
    defaultValue: false,
  );

  // ---------------------------------------------------------------------------
  // 7. HTTP HEADERS
  // ---------------------------------------------------------------------------

  static const String contentTypeJson = 'application/json';

  static const String acceptJson = 'application/json';

  static const String headerContentType = 'Content-Type';

  static const String headerAccept = 'Accept';

  static const String headerAuthorization = 'Authorization';

  static const String bearerTokenPrefix = 'Bearer';

  /// Default headers for JSON requests.
  ///
  /// Add authorization tokens dynamically when making authenticated requests.
  static const Map<String, String> defaultHeaders = <String, String>{
    headerAccept: acceptJson,
    headerContentType: contentTypeJson,
  };

  // ---------------------------------------------------------------------------
  // 8. DIAGNOSTICS
  // ---------------------------------------------------------------------------

  /// Disabled by default to reduce the risk of exposing sensitive data.
  static const bool enableApiLogging = bool.fromEnvironment(
    'ENABLE_API_LOGGING',
    defaultValue: false,
  );

  // ---------------------------------------------------------------------------
  // 9. CONFIGURATION VALIDATION
  // ---------------------------------------------------------------------------

  /// Call once during startup, before runApp().
  ///
  /// This validates local configuration only. It does not test API availability.
  static void validate() {
    if (!supportedEnvironments.contains(environment)) {
      throw StateError(
        'Invalid APP_ENV "$environment". Supported environments: '
        '${supportedEnvironments.join(', ')}.',
      );
    }

    // Accessing apiBaseUri also ensures the configured URL has been parsed.
    final Uri uri = apiBaseUri;

    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw StateError('API_BASE_URL must use HTTP or HTTPS.');
    }

    if (isProduction && uri.scheme != 'https') {
      throw StateError('Production builds require an HTTPS API_BASE_URL.');
    }

    if (defaultPage < 1) {
      throw StateError('defaultPage must be greater than zero.');
    }

    if (defaultPageSize < 1 || defaultPageSize > maximumPageSize) {
      throw StateError(
        'defaultPageSize must be between 1 and $maximumPageSize.',
      );
    }

    if (connectionTimeout.inMilliseconds <= 0 ||
        receiveTimeout.inMilliseconds <= 0 ||
        sendTimeout.inMilliseconds <= 0 ||
        requestTimeout.inMilliseconds <= 0) {
      throw StateError('All network timeouts must be greater than zero.');
    }
  }

  // ---------------------------------------------------------------------------
  // 10. INTERNAL URL HELPERS
  // ---------------------------------------------------------------------------

  static Uri _parseApiBaseUrl(String value) {
    final String normalized = value.trim();

    if (normalized.isEmpty) {
      throw StateError(
        'API_BASE_URL cannot be empty. Configure it using '
        '--dart-define=API_BASE_URL=http://your-host:8001/api/v1.',
      );
    }

    final Uri uri;

    try {
      uri = Uri.parse(normalized);
    } on FormatException catch (error) {
      throw StateError('API_BASE_URL is invalid: ${error.message}');
    }

    if (!uri.hasScheme || uri.host.isEmpty) {
      throw StateError(
        'API_BASE_URL must be an absolute URL with a hostname or IP address.',
      );
    }

    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw StateError('API_BASE_URL must use HTTP or HTTPS.');
    }

    if (uri.userInfo.isNotEmpty) {
      throw StateError(
        'Do not include usernames or passwords in API_BASE_URL.',
      );
    }

    if (uri.hasQuery || uri.hasFragment) {
      throw StateError(
        'API_BASE_URL must not contain a query string or fragment.',
      );
    }

    if (uri.port < 1 || uri.port > 65535) {
      throw StateError('API_BASE_URL contains an invalid port.');
    }

    final String normalizedUrl = _removeTrailingSlashes(uri.toString());

    return Uri.parse(normalizedUrl);
  }

  static String _removeTrailingSlashes(String value) {
    String result = value;

    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }

    return result;
  }
}
