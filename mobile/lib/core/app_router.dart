library;

import 'package:flutter/material.dart';

/// Application route constants for SmartTrip Ethiopia.
abstract final class AppRoutes {
  AppRoutes._();

  static const String splash = '/';
  static const String onboarding = '/onboarding';
  static const String home = '/home';

  static const String login = '/login';
  static const String register = '/register';
  static const String forgotPassword = '/forgot-password';

  static const String search = '/search';
  static const String tripDetails = '/trip-details';

  static const String seatSelection = '/seat-selection';
  static const String booking = '/booking';
  static const String bookingConfirmation = '/booking-confirmation';
  static const String payment = '/payment';

  static const String tickets = '/tickets';
  static const String notifications = '/notifications';
  static const String profile = '/profile';
  static const String support = '/support';

  static const String management = '/management';
  static const String admin = '/admin';

  static const Set<String> publicRoutes = <String>{
    splash,
    onboarding,
    login,
    register,
    forgotPassword,
  };

  static const Set<String> all = <String>{
    splash,
    onboarding,
    home,
    login,
    register,
    forgotPassword,
    search,
    tripDetails,
    seatSelection,
    booking,
    bookingConfirmation,
    payment,
    tickets,
    notifications,
    profile,
    support,
    management,
    admin,
  };
}

typedef AppRouteBuilder = Widget Function(BuildContext context);
typedef AppArgumentRouteBuilder =
    Widget Function(BuildContext context, Object? arguments);
typedef AuthStateProvider = bool Function();

@immutable
class TripDetailsArguments {
  const TripDetailsArguments({required this.tripId});

  final String tripId;

  void validate() {
    _requireIdentifier(tripId, 'tripId');
  }
}

@immutable
class SeatSelectionArguments {
  const SeatSelectionArguments({
    required this.tripId,
    this.farePerSeat,
    this.currency = 'ETB',
    this.tripTitle,
    this.origin,
    this.destination,
    this.departureAt,
  });

  final String tripId;
  final double? farePerSeat;
  final String currency;
  final String? tripTitle;
  final String? origin;
  final String? destination;
  final DateTime? departureAt;

  void validate() {
    _requireIdentifier(tripId, 'tripId');

    if (farePerSeat != null && (!farePerSeat!.isFinite || farePerSeat! < 0)) {
      throw ArgumentError('farePerSeat must be a finite non-negative value.');
    }

    if (currency.trim().isEmpty) {
      throw ArgumentError('currency must not be empty.');
    }
  }
}

@immutable
class BookingArguments {
  const BookingArguments({
    required this.tripId,
    required this.userId,
    this.selectedSeatIds = const <String>[],
    this.totalAmount = 0.0,
  });

  final String tripId;
  final String userId;
  final List<String> selectedSeatIds;
  final double totalAmount;

  void validate() {
    _requireIdentifier(tripId, 'tripId');
    _requireIdentifier(userId, 'userId');

    if (selectedSeatIds.any((String id) => id.trim().isEmpty)) {
      throw ArgumentError('Selected seat identifiers cannot be empty.');
    }

    if (selectedSeatIds.toSet().length != selectedSeatIds.length) {
      throw ArgumentError('Duplicate seat identifiers are not allowed.');
    }

    if (!totalAmount.isFinite || totalAmount < 0) {
      throw ArgumentError('Total amount must be a finite non-negative value.');
    }
  }
}

@immutable
class BookingConfirmationArguments {
  const BookingConfirmationArguments({
    required this.bookingId,
    required this.bookingReference,
    required this.totalAmount,
  });

  final String bookingId;
  final String bookingReference;
  final double totalAmount;

  void validate() {
    _requireIdentifier(bookingId, 'bookingId');
    _requireIdentifier(bookingReference, 'bookingReference');

    if (!totalAmount.isFinite || totalAmount < 0) {
      throw ArgumentError('Total amount must be a finite non-negative value.');
    }
  }
}

@immutable
class PaymentArguments {
  const PaymentArguments({
    required this.bookingId,
    this.amount = 0.0,
    this.currency = 'ETB',
    this.origin,
    this.destination,
    this.departureDate,
    this.seatNumbers = const <String>[],
  });

  final String bookingId;
  final double amount;
  final String currency;
  final String? origin;
  final String? destination;
  final DateTime? departureDate;
  final List<String> seatNumbers;

  void validate() {
    _requireIdentifier(bookingId, 'bookingId');

    if (!amount.isFinite || amount < 0) {
      throw ArgumentError('amount must be a finite non-negative value.');
    }

    if (currency.trim().isEmpty) {
      throw ArgumentError('currency must not be empty.');
    }
  }
}

void _requireIdentifier(String value, String fieldName) {
  if (value.trim().isEmpty) {
    throw ArgumentError.value(
      value,
      fieldName,
      'Identifier must not be empty.',
    );
  }
}

String? _validateRouteArguments(String routeName, Object? arguments) {
  switch (routeName) {
    case AppRoutes.tripDetails:
      if (arguments is! TripDetailsArguments) {
        return 'TripDetailsArguments are required.';
      }
      try {
        arguments.validate();
      } on ArgumentError catch (error) {
        return error.message.toString();
      }
      return null;

    case AppRoutes.seatSelection:
      if (arguments is! SeatSelectionArguments) {
        return 'SeatSelectionArguments are required.';
      }
      try {
        arguments.validate();
      } on ArgumentError catch (error) {
        return error.message.toString();
      }
      return null;

    case AppRoutes.booking:
      if (arguments is! BookingArguments) {
        return 'BookingArguments are required.';
      }
      try {
        arguments.validate();
      } on ArgumentError catch (error) {
        return error.message.toString();
      }
      return null;

    case AppRoutes.bookingConfirmation:
      if (arguments is! BookingConfirmationArguments) {
        return 'BookingConfirmationArguments are required.';
      }
      try {
        arguments.validate();
      } on ArgumentError catch (error) {
        return error.message.toString();
      }
      return null;

    case AppRoutes.payment:
      if (arguments is! PaymentArguments) {
        return 'PaymentArguments are required.';
      }
      try {
        arguments.validate();
      } on ArgumentError catch (error) {
        return error.message.toString();
      }
      return null;

    default:
      return null;
  }
}

/// Centralized, production-oriented route registry and navigation guard.
abstract final class AppRouter {
  AppRouter._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static Map<String, WidgetBuilder> _builders = const <String, WidgetBuilder>{};
  static Map<String, AppArgumentRouteBuilder> _argumentBuilders =
      const <String, AppArgumentRouteBuilder>{};
  static AuthStateProvider? _isAuthenticated;
  static bool _configured = false;

  static bool get isConfigured => _configured;

  static Set<String> get registeredRoutes => <String>{
    ..._builders.keys,
    ..._argumentBuilders.keys,
  };

  static void configure({
    required Map<String, WidgetBuilder> routes,
    Map<String, AppArgumentRouteBuilder> argumentRoutes =
        const <String, AppArgumentRouteBuilder>{},
    AuthStateProvider? isAuthenticated,
  }) {
    if (routes.isEmpty && argumentRoutes.isEmpty) {
      throw ArgumentError('At least one route builder must be registered.');
    }

    final Map<String, WidgetBuilder> standardRoutes =
        Map<String, WidgetBuilder>.from(routes);
    final Map<String, AppArgumentRouteBuilder> dynamicRoutes =
        Map<String, AppArgumentRouteBuilder>.from(argumentRoutes);

    final Set<String> allRegisteredNames = <String>{
      ...standardRoutes.keys,
      ...dynamicRoutes.keys,
    };

    final List<String> invalidRoutes = allRegisteredNames
        .where(
          (String name) => name.trim().isEmpty || !AppRoutes.all.contains(name),
        )
        .toList(growable: false);

    if (invalidRoutes.isNotEmpty) {
      throw ArgumentError(
        'Unrecognized route names: ${invalidRoutes.join(', ')}',
      );
    }

    final Set<String> duplicateRoutes = standardRoutes.keys
        .toSet()
        .intersection(dynamicRoutes.keys.toSet());

    if (duplicateRoutes.isNotEmpty) {
      throw ArgumentError(
        'Routes cannot have both standard and argument-aware builders: '
        '${duplicateRoutes.join(', ')}',
      );
    }

    if (!standardRoutes.containsKey(AppRoutes.splash)) {
      throw ArgumentError(
        'A standard splash route builder must be registered.',
      );
    }

    if (!standardRoutes.containsKey(AppRoutes.home)) {
      throw ArgumentError('A standard home route builder must be registered.');
    }

    final Set<String> requiredArgumentRoutes = <String>{
      AppRoutes.tripDetails,
      AppRoutes.seatSelection,
      AppRoutes.booking,
      AppRoutes.bookingConfirmation,
      AppRoutes.payment,
    };

    for (final String routeName in requiredArgumentRoutes) {
      if (standardRoutes.containsKey(routeName)) {
        throw ArgumentError(
          '$routeName requires an argument-aware route builder.',
        );
      }
    }

    _builders = Map<String, WidgetBuilder>.unmodifiable(standardRoutes);
    _argumentBuilders = Map<String, AppArgumentRouteBuilder>.unmodifiable(
      dynamicRoutes,
    );
    _isAuthenticated = isAuthenticated;
    _configured = true;

    debugPrint(
      '[SmartTrip Router] Registered '
      '${allRegisteredNames.length} application routes.',
    );
  }

  /// Clears back-stack and navigates cleanly to [AppRoutes.home] after login.
  static Future<void> navigateToHome(BuildContext? context) async {
    final NavigatorState? navigator = context != null && context.mounted
        ? Navigator.of(context)
        : navigatorKey.currentState;

    if (navigator == null) {
      debugPrint('[SmartTrip Router] Navigator unavailable for home redirect.');
      return;
    }

    await navigator.pushNamedAndRemoveUntil(
      AppRoutes.home,
      (Route<dynamic> route) => false,
    );
  }

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final String? name = settings.name;

    if (!_configured || name == null || name.isEmpty) {
      return _errorRoute(settings, 'Invalid or unconfigured route.');
    }

    final bool authenticated = _isAuthenticated?.call() ?? true;
    final bool isPublic = AppRoutes.publicRoutes.contains(name);

    if (!authenticated && !isPublic && name != AppRoutes.home) {
      return _buildRoute(
        RouteSettings(name: AppRoutes.login, arguments: settings.arguments),
        AppRoutes.login,
        null,
      );
    }

    final String? validationError = _validateRouteArguments(
      name,
      settings.arguments,
    );
    if (validationError != null) {
      return _errorRoute(settings, validationError);
    }

    return _buildRoute(settings, name, settings.arguments);
  }

  static Route<dynamic> _buildRoute(
    RouteSettings settings,
    String targetRoute,
    Object? arguments,
  ) {
    final AppArgumentRouteBuilder? argBuilder = _argumentBuilders[targetRoute];
    if (argBuilder != null) {
      return MaterialPageRoute<dynamic>(
        settings: settings,
        builder: (BuildContext context) => argBuilder(context, arguments),
      );
    }

    final WidgetBuilder? builder = _builders[targetRoute];
    if (builder != null) {
      return MaterialPageRoute<dynamic>(settings: settings, builder: builder);
    }

    return _errorRoute(settings, 'Route "$targetRoute" was not found.');
  }

  static Route<dynamic> onUnknownRoute(RouteSettings settings) {
    return _errorRoute(settings, 'Unknown route: ${settings.name ?? ''}');
  }

  static Route<dynamic> _errorRoute(RouteSettings settings, String message) {
    return MaterialPageRoute<dynamic>(
      settings: settings,
      builder: (BuildContext context) {
        return Scaffold(
          appBar: AppBar(title: const Text('Navigation Error')),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(message, textAlign: TextAlign.center),
            ),
          ),
        );
      },
    );
  }
}
