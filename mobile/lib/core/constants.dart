/// SmartTrip Ethiopia
/// Central application constants and runtime configuration.
///
/// Keep configuration here. Never store passwords, payment-provider secrets,
/// private API keys, or database credentials in a Flutter application.
library;

abstract final class AppConstants {
  AppConstants._();

  static const String appName = 'SmartTrip Ethiopia';
  static const String appDescription =
      'Digital transportation and tourism management platform';

  static const String appVersion = '1.0.0';

  static const String supportEmail = '';
  static const String supportPhone = '';

  static const String defaultCountryCode = '+251';
  static const String defaultCountryName = 'Ethiopia';

  static const String defaultLocale = 'en';
  static const String amharicLocale = 'am';

  static const int minimumSupportedAge = 18;

  static const bool enableDebugLogging = bool.fromEnvironment(
    'ENABLE_DEBUG_LOGGING',
    defaultValue: false,
  );
}

/// Environment configuration supplied at build time.
///
/// Development example:
/// flutter run --dart-define=APP_ENV=development
///
/// Production example:
/// flutter build apk --release
///   --dart-define=APP_ENV=production
///   --dart-define=API_BASE_URL=https://api.example.com
abstract final class AppEnvironment {
  AppEnvironment._();

  static const String name = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );

  static const bool isProduction = name == 'production';
  static const bool isDevelopment = name == 'development';
  static const bool isStaging = name == 'staging';
}

/// Backend connection settings.
///
/// Android emulator:
///   https://smarttrip-ethiopia-api.onrender.com
///
/// Physical Android device:
///   Pass your computer's reachable LAN IP through API_BASE_URL.
///
/// Production:
///   Supply your actual HTTPS API domain at build time.
///
/// Do not assume that the development URL works on a physical device.
abstract final class ApiConstants {
  ApiConstants._();

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://smarttrip-ethiopia-api.onrender.com',
  );

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 30);
  static const Duration sendTimeout = Duration(seconds: 30);

  static const int maxRetries = 2;
  static const Duration retryDelay = Duration(milliseconds: 500);

  static const Map<String, String> defaultHeaders = <String, String>{
    'Accept': 'application/json',
    'Content-Type': 'application/json',
  };

  /// Returns the configured API origin without trailing slashes.
  static String get normalizedBaseUrl {
    return baseUrl.replaceFirst(RegExp(r'/+$'), '');
  }

  /// Validate configuration before initializing the API client.
  ///
  /// This checks URL structure and rejects plain HTTP for production.
  static void validateConfiguration() {
    final Uri? uri = Uri.tryParse(normalizedBaseUrl);

    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw StateError(
        'Invalid API_BASE_URL. Configure a valid HTTP or HTTPS URL.',
      );
    }

    if (isProductionUrlInsecure(uri)) {
      throw StateError('Production API_BASE_URL must use HTTPS.');
    }
  }

  static bool isProductionUrlInsecure(Uri uri) {
    return AppEnvironment.isProduction && uri.scheme != 'https';
  }
}

/// Shared pagination defaults.
abstract final class PaginationConstants {
  PaginationConstants._();

  static const int defaultPage = 1;
  static const int defaultPageSize = 20;
  static const int minimumPageSize = 1;
  static const int maximumPageSize = 100;

  static const int initialListPage = 1;
  static const int prefetchThreshold = 5;
}

/// Client-side validation limits.
///
/// These improve usability but do not replace backend validation.
abstract final class ValidationConstants {
  ValidationConstants._();

  static const int minimumNameLength = 2;
  static const int maximumNameLength = 100;

  static const int minimumPasswordLength = 8;
  static const int maximumPasswordLength = 128;

  static const int maximumEmailLength = 254;
  static const int maximumPhoneLength = 20;

  static const int maximumSearchLength = 120;
  static const int maximumPassengerNameLength = 100;
  static const int maximumCancellationReasonLength = 500;
}

/// Keys for local, non-secret application preferences.
///
/// These names are proposed defaults. Reuse your existing keys if other
/// files already depend on different names.
///
/// Do not store access tokens here unless your storage implementation
/// provides appropriate platform-backed secure storage.
abstract final class StorageKeys {
  StorageKeys._();

  static const String themeMode = 'theme_mode';
  static const String locale = 'locale';
  static const String onboardingCompleted = 'onboarding_completed';
  static const String lastSelectedOrigin = 'last_selected_origin';
  static const String lastSelectedDestination = 'last_selected_destination';
  static const String notificationsEnabled = 'notifications_enabled';
}

/// Standard date and time formats for display.
abstract final class DateTimeFormats {
  DateTimeFormats._();

  static const String date = 'yyyy-MM-dd';
  static const String displayDate = 'dd MMM yyyy';
  static const String displayDateTime = 'dd MMM yyyy, HH:mm';
  static const String time24Hour = 'HH:mm';
  static const String iso8601 = "yyyy-MM-dd'T'HH:mm:ss";
}

/// Booking-related display and client-side limits.
///
/// The backend remains the authoritative source for seat availability,
/// booking status, fares, and cancellation eligibility.
abstract final class BookingConstants {
  BookingConstants._();

  static const int minimumSeatsPerBooking = 1;
  static const int maximumSeatsPerBooking = 10;

  static const int bookingReferenceDisplayLength = 12;
}

/// Ticket and QR display settings.
///
/// QR dimensions are UI hints, not security controls.
abstract final class TicketConstants {
  TicketConstants._();

  static const double qrCodeSize = 220;
  static const double minimumQrCodeSize = 160;
  static const double maximumQrCodeSize = 280;
}

/// Animation and layout defaults.
abstract final class UiConstants {
  UiConstants._();

  static const Duration animationDuration = Duration(milliseconds: 250);
  static const Duration shortAnimationDuration = Duration(milliseconds: 150);
  static const Duration longAnimationDuration = Duration(milliseconds: 400);

  static const double spacingXs = 4;
  static const double spacingSm = 8;
  static const double spacingMd = 16;
  static const double spacingLg = 24;
  static const double spacingXl = 32;

  static const double borderRadiusSm = 8;
  static const double borderRadiusMd = 12;
  static const double borderRadiusLg = 20;

  static const double minimumTapTarget = 48;
}
