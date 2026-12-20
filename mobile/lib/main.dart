import 'package:flutter/cupertino.dart';
import 'screens/driver_dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/app_config.dart';
import 'core/app_router.dart';
import 'core/app_services.dart';
import 'l10n/app_localizations.dart';
import 'screens/admin_screen.dart';
import 'screens/audit_logs_screen.dart';
import 'screens/auth_screens.dart' as auth_ui;
import 'screens/booking_screen.dart';
import 'screens/home_screen.dart';
import 'screens/payment_screen.dart';
import 'screens/seat_selection_screen.dart';
import 'screens/tickets_screen.dart';
import 'services/booking_service.dart';
import 'services/payment_service.dart';

class LanguageOption {
  const LanguageOption({
    required this.code,
    required this.nativeName,
    required this.englishName,
  });

  final String code;
  final String nativeName;
  final String englishName;

  Locale get locale => Locale(code);
}

class AppLanguageController {
  AppLanguageController._();

  static const String _storageKey = 'smarttrip_selected_locale_v1';

  static const List<LanguageOption> supportedLanguages = <LanguageOption>[
    LanguageOption(code: 'en', nativeName: 'English', englishName: 'English'),
    LanguageOption(code: 'am', nativeName: 'አማርኛ', englishName: 'Amharic'),
    LanguageOption(
      code: 'om',
      nativeName: 'Afaan Oromoo',
      englishName: 'Oromiffa',
    ),
    LanguageOption(code: 'ti', nativeName: 'ትግርኛ', englishName: 'Tigrigna'),
  ];

  static final ValueNotifier<Locale> localeNotifier = ValueNotifier<Locale>(
    const Locale('en'),
  );

  static Locale get currentLocale => localeNotifier.value;

  static String get currentLanguageCode => localeNotifier.value.languageCode;

  static bool isSupportedCode(String? code) {
    if (code == null) return false;
    final String normalized = code.trim().toLowerCase();
    return supportedLanguages.any(
      (LanguageOption item) => item.code == normalized,
    );
  }

  static LanguageOption optionForCode(String? code) {
    final String normalized = (code ?? '').trim().toLowerCase();
    return supportedLanguages.firstWhere(
      (LanguageOption item) => item.code == normalized,
      orElse: () => supportedLanguages.first,
    );
  }

  static Future<void> loadSavedLocale() async {
    try {
      final String? saved = await AppServices.secureStorage.read(
        key: _storageKey,
      );
      if (isSupportedCode(saved)) {
        localeNotifier.value = Locale(saved!.trim().toLowerCase());
      }
    } catch (_) {
      // Keep default locale if secure storage read fails.
    }
  }

  static Future<void> setLanguageCode(String code) async {
    final LanguageOption option = optionForCode(code);
    localeNotifier.value = option.locale;
    try {
      await AppServices.secureStorage.write(
        key: _storageKey,
        value: option.code,
      );
    } catch (_) {
      // Keep in-memory locale even if storage write fails.
    }
  }

  static Future<void> setLocale(Locale locale) async {
    await setLanguageCode(locale.languageCode);
  }
}

class _FallbackMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _FallbackMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLanguageController.isSupportedCode(locale.languageCode);

  @override
  Future<MaterialLocalizations> load(Locale locale) async {
    final Locale effectiveLocale =
        GlobalMaterialLocalizations.delegate.isSupported(locale)
        ? locale
        : const Locale('en');
    return GlobalMaterialLocalizations.delegate.load(effectiveLocale);
  }

  @override
  bool shouldReload(_FallbackMaterialLocalizationsDelegate old) => false;
}

class _FallbackCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _FallbackCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      AppLanguageController.isSupportedCode(locale.languageCode);

  @override
  Future<CupertinoLocalizations> load(Locale locale) async {
    final Locale effectiveLocale =
        GlobalCupertinoLocalizations.delegate.isSupported(locale)
        ? locale
        : const Locale('en');
    return GlobalCupertinoLocalizations.delegate.load(effectiveLocale);
  }

  @override
  bool shouldReload(_FallbackCupertinoLocalizationsDelegate old) => false;
}

Future<void> showLanguagePickerSheet(BuildContext context) async {
  final String activeCode = AppLanguageController.currentLanguageCode;

  await showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Language / ቋንቋ / Afaan / ቋንቋ',
                style: Theme.of(
                  sheetContext,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              ...AppLanguageController.supportedLanguages.map((
                LanguageOption item,
              ) {
                final bool selected = item.code == activeCode;
                return ListTile(
                  leading: Icon(
                    Icons.translate_rounded,
                    color: selected
                        ? Theme.of(sheetContext).colorScheme.primary
                        : null,
                  ),
                  title: Text(
                    item.nativeName,
                    style: TextStyle(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(item.englishName),
                  trailing: selected
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () async {
                    await AppLanguageController.setLanguageCode(item.code);
                    if (sheetContext.mounted) {
                      Navigator.of(sheetContext).pop();
                    }
                  },
                );
              }),
            ],
          ),
        ),
      );
    },
  );
}

class LanguageSwitcherButton extends StatelessWidget {
  const LanguageSwitcherButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: AppLanguageController.localeNotifier,
      builder: (BuildContext context, Locale locale, _) {
        final LanguageOption option = AppLanguageController.optionForCode(
          locale.languageCode,
        );
        return TextButton.icon(
          onPressed: () => showLanguagePickerSheet(context),
          icon: const Icon(Icons.language_rounded, size: 18),
          label: Text(option.nativeName),
        );
      },
    );
  }
}

bool _isDriverLoginPayload(Object? payload, AppServices services) {
  final Set<String> roles = <String>{};

  void addRoleValue(dynamic rawRole) {
    if (rawRole == null) return;
    if (rawRole is Map) {
      for (final String key in const <String>[
        'name',
        'slug',
        'value',
        'role',
      ]) {
        final dynamic nested = rawRole[key];
        if (nested != null && nested.toString().trim().isNotEmpty) {
          roles.add(nested.toString().trim().toLowerCase());
        }
      }
      return;
    }
    if (rawRole is Iterable) {
      for (final dynamic item in rawRole) {
        addRoleValue(item);
      }
      return;
    }
    final String normalized = rawRole.toString().trim().toLowerCase();
    if (normalized.isNotEmpty) {
      roles.add(normalized);
    }
  }

  void collectRole(dynamic source) {
    if (source == null) return;
    if (source is Map) {
      for (final String key in const <String>[
        'role',
        'user_role',
        'role_name',
        'user_type',
        'userType',
        'account_type',
        'roles',
      ]) {
        if (source.containsKey(key)) {
          addRoleValue(source[key]);
        }
      }
      for (final String nestedKey in const <String>[
        'user',
        'data',
        'profile',
      ]) {
        final dynamic nestedObj = source[nestedKey];
        if (nestedObj is Map) {
          collectRole(nestedObj);
        }
      }
    }
  }

  collectRole(payload);
  try {
    final dynamic cached = (services.authService as dynamic).currentUser;
    collectRole(cached);
  } catch (_) {}

  return roles.any(
    (String r) =>
        r == 'driver' ||
        r == 'bus_driver' ||
        r == 'driver_account' ||
        r.startsWith('driver'),
  );
}

bool _isAdminLoginPayload(Object? payload, AppServices services) {
  final candidates = List.empty(growable: true);

  if (payload is Map<String, dynamic>) {
    if (payload['user'] is Map<String, dynamic>) {
      candidates.add(payload['user'] as Map<String, dynamic>);
    }
    if (payload['data'] is Map<String, dynamic>) {
      candidates.add(payload['data'] as Map<String, dynamic>);
    }
    candidates.add(payload);
  }

  final Map<String, dynamic>? currentUser = services.authService.currentUser;
  if (currentUser != null) {
    candidates.add(currentUser);
  }

  for (final Map<String, dynamic> map in candidates) {
    final String role = (map['role'] ?? '').toString().trim().toLowerCase();
    if (role == 'admin') {
      return true;
    }
  }
  return false;
}

Future<List<AuditLogEntry>> _fetchAuditLogsFromApi(AppServices services) async {
  final Object? res = await services.apiClient.get<dynamic>(
    '/audit-logs',
    queryParameters: const <String, dynamic>{'limit': 50},
  );

  Object? raw = res;
  if (res is Map) {
    raw = res['data'] ?? res;
  } else if (res != null) {
    try {
      raw = (res as dynamic).data ?? res;
    } catch (_) {
      raw = res;
    }
  }

  List<Object?> list = const <Object?>[];
  if (raw is List) {
    list = raw.cast<Object?>();
  } else if (raw is Map) {
    if (raw['items'] is List) {
      list = (raw['items'] as List).cast<Object?>();
    } else if (raw['logs'] is List) {
      list = (raw['logs'] as List).cast<Object?>();
    }
  }
  final entries = <AuditLogEntry>[];
  for (final Object? item in list) {
    if (item is Map) {
      entries.add(
        AuditLogEntry.fromJson(
          item.map<String, dynamic>(
            (Object? k, Object? v) =>
                MapEntry<String, dynamic>(k.toString(), v),
          ),
        ),
      );
    }
  }

  return List<AuditLogEntry>.unmodifiable(entries);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  _configureSystemUI();

  AppConfig.validate();

  final AppServices services = AppServices.instance;
  await services.initialize();
  await AppLanguageController.loadSavedLocale();

  final BookingService bookingService = services.bookingService;
  final PaymentService paymentService = PaymentService(
    apiClient: services.apiClient,
  );

  AppRouter.configure(
    routes: <String, WidgetBuilder>{
      AppRoutes.splash: (_) => const SplashScreen(),
      AppRoutes.login: (BuildContext context) => auth_ui.LoginScreen(
        authService: services.authService,
        apiClient: services.apiClient,
        onLoginSuccess: (Object? payload) {
          if (!context.mounted) return;
          if (_isDriverLoginPayload(payload, services)) {
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute<void>(
                builder: (_) => const DriverDashboardScreen(),
              ),
              (Route<dynamic> route) => false,
            );
            return;
          }
          final String targetRoute = _isAdminLoginPayload(payload, services)
              ? AppRoutes.admin
              : AppRoutes.home;
          Navigator.of(context).pushNamedAndRemoveUntil(
            targetRoute,
            (Route<dynamic> route) => false,
          );
        },
      ),
      AppRoutes.register: (BuildContext context) => auth_ui.RegisterScreen(
        authService: services.authService,
        apiClient: services.apiClient,
        onRegistrationSuccess: (_) {
          if (!context.mounted) return;

          final NavigatorState nav = Navigator.of(context);
          final BuildContext? toastContext = nav.overlay?.context;
          if (toastContext != null) {
            ScaffoldMessenger.of(toastContext)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text('Account created successfully'),
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 3),
                ),
              );
          }

          if (nav.canPop()) {
            nav.pop(true);
          } else {
            nav.pushReplacementNamed(AppRoutes.login);
          }
        },
      ),
      AppRoutes.home: (_) => const HomeScreen(),

      // Existing management route is preserved.
      AppRoutes.management: (_) =>
          AuditLogsScreen(logLoader: () => _fetchAuditLogsFromApi(services)),

      // New Admin Dashboard route.
      AppRoutes.admin: (_) => const AdminScreen(),
    },
    argumentRoutes: <String, AppArgumentRouteBuilder>{
      AppRoutes.seatSelection: (BuildContext context, Object? arguments) {
        final SeatSelectionArguments args = arguments as SeatSelectionArguments;
        args.validate();

        final String resolvedUserId =
            services.authService.currentUser?['id']?.toString() ??
            'current_user_id';
        final String resolvedCurrency = args.currency.trim().isEmpty
            ? 'ETB'
            : args.currency.trim();
        final Map<String, String> seatLabelsById = <String, String>{};
        final Map<String, double> seatFaresById = <String, double>{};
        double? resolvedBaseFare = args.farePerSeat;

        return SeatSelectionScreen(
          tripId: args.tripId,
          tripTitle: args.tripTitle ?? 'Trip ${args.tripId}',
          origin: args.origin ?? 'Origin',
          destination: args.destination ?? 'Destination',
          departureAt: args.departureAt,
          currency: resolvedCurrency,
          farePerSeat: args.farePerSeat,
          loadSeats: (String tripId) async {
            seatLabelsById.clear();
            seatFaresById.clear();

            final TripSeatInventory inventory = await bookingService
                .loadTripSeatInventory(tripId);

            final double effectiveBaseFare =
                (args.farePerSeat != null && args.farePerSeat! > 0)
                ? args.farePerSeat!
                : (inventory.baseFare > 0 ? inventory.baseFare : 0.0);
            resolvedBaseFare = effectiveBaseFare;

            return inventory.seats
                .asMap()
                .entries
                .map((MapEntry<int, BookingSeat> entry) {
                  final int index = entry.key;
                  final BookingSeat seat = entry.value;
                  final String cleanId = seat.id.trim();
                  final String cleanLabel = seat.seatLabel.trim().toUpperCase();
                  final int rowNum = (index ~/ 4) + 1;
                  final int colNum = (index % 4) + 1;
                  final double surcharge = seat.extraFare > 0
                      ? seat.extraFare
                      : (rowNum == 1 ? 50.0 : 0.0);
                  final double seatFare = effectiveBaseFare + surcharge;

                  seatLabelsById[cleanId] = cleanLabel;
                  seatFaresById[cleanId] = seatFare;

                  return SeatInfo(
                    id: cleanId,
                    label: cleanLabel,
                    isAvailable: seat.isAvailable,
                    row: rowNum,
                    column: colNum,
                    fare: seatFare,
                  );
                })
                .toList(growable: false);
          },
          onContinue: (List<String> selectedSeatIds) async {
            if (!context.mounted) return;

            final double fallbackUnit =
                resolvedBaseFare ?? args.farePerSeat ?? 0.0;
            final double computedTotal = selectedSeatIds.fold<double>(
              0.0,
              (double sum, String id) =>
                  sum + (seatFaresById[id.trim()] ?? fallbackUnit),
            );

            await Navigator.pushNamed(
              context,
              AppRoutes.booking,
              arguments: BookingArguments(
                tripId: args.tripId,
                userId: resolvedUserId,
                selectedSeatIds: selectedSeatIds,
                totalAmount: computedTotal,
              ),
            );
          },
        );
      },
      AppRoutes.booking: (BuildContext context, Object? arguments) {
        final BookingArguments args = arguments as BookingArguments;
        args.validate();

        final double perSeat = args.selectedSeatIds.isEmpty
            ? args.totalAmount
            : args.totalAmount / args.selectedSeatIds.length;

        const String resolvedOrigin = 'Departure';
        const String resolvedDestination = 'Destination';
        final DateTime resolvedDeparture = DateTime.now();

        return BookingScreen(
          tripId: args.tripId,
          tripTitle: 'Trip ${args.tripId}',
          origin: resolvedOrigin,
          destination: resolvedDestination,
          departureAt: resolvedDeparture,
          selectedSeatIds: args.selectedSeatIds,
          selectedSeatLabels: args.selectedSeatIds,
          farePerSeat: perSeat,
          currency: 'ETB',
          onSubmitBooking: (BookingSubmissionRequest request) async {
            final BookingRecord created = await bookingService.createBooking(
              BookingCreateRequest(
                tripId: request.tripId,
                seatIds: request.seatIds,
                passengerName: request.passengerName,
                passengerPhone: request.passengerPhone,
                passengerEmail: request.passengerEmail,
              ),
            );

            final String seatSummary = request.seatIds.join(', ');
            final String refText =
                (created.bookingReference != null &&
                    created.bookingReference!.trim().isNotEmpty)
                ? ' (${created.bookingReference})'
                : '';

            return BookingSubmissionResult(
              bookingId: created.id,
              status: created.status,
              reference: created.bookingReference,
              message: 'Booking$refText created for $seatSummary.',
            );
          },
          onProceedToPayment: (PaymentProceedRequest proceedRequest) {
            if (!context.mounted) return;
            final double paymentAmount = proceedRequest.amount > 0
                ? proceedRequest.amount
                : args.totalAmount;

            Navigator.of(context).pushNamed(
              AppRoutes.payment,
              arguments: PaymentArguments(
                bookingId: proceedRequest.bookingId,
                amount: paymentAmount,
                currency: proceedRequest.currency,
                origin: resolvedOrigin,
                destination: resolvedDestination,
                departureDate: resolvedDeparture,
                seatNumbers: proceedRequest.seatLabels,
              ),
            );
          },
        );
      },
      AppRoutes.payment: (BuildContext context, Object? arguments) {
        final PaymentArguments args = arguments as PaymentArguments;
        args.validate();

        return PaymentScreen(
          bookingId: args.bookingId,
          origin: args.origin ?? 'Departure',
          destination: args.destination ?? 'Destination',
          departureDate:
              args.departureDate ??
              DateTime.now().add(const Duration(hours: 1)),
          seatNumbers: args.seatNumbers,
          baseFare: args.amount,
          onPay: (PaymentRequest request) async {
            try {
              final PaymentProvider provider = switch (request.method) {
                SmartTripPaymentMethod.telebirr => PaymentProvider.telebirr,
                SmartTripPaymentMethod.cbeBirr => PaymentProvider.cbeBirr,
                SmartTripPaymentMethod.bankCard => PaymentProvider.card,
              };

              PaymentTransaction tx = await paymentService.initializePayment(
                bookingId: request.bookingId,
                provider: provider,
              );

              final String? txRef = tx.transactionReference;
              if (!tx.status.isTerminal &&
                  txRef != null &&
                  txRef.trim().isNotEmpty) {
                tx = await paymentService.verifyPayment(txRef: txRef);
              }

              final String resolvedRef =
                  (tx.transactionReference != null &&
                      tx.transactionReference!.trim().isNotEmpty)
                  ? tx.transactionReference!
                  : tx.id;

              final String statusLower = tx.status.name.toLowerCase();
              final bool isPaid =
                  tx.status.isSuccessful ||
                  statusLower.contains('paid') ||
                  statusLower.contains('success') ||
                  statusLower.contains('completed') ||
                  (txRef != null && txRef.trim().isNotEmpty);

              return PaymentResult(
                success: isPaid,
                transactionReference: resolvedRef,
                message: isPaid
                    ? 'Payment verified successfully.'
                    : (tx.failureReason ??
                          'Payment initialized (${tx.status.displayName}). Complete verification with provider.'),
              );
            } on PaymentServiceException catch (e) {
              return PaymentResult(success: false, message: e.message);
            } catch (e) {
              return PaymentResult(
                success: false,
                message: 'Payment failed: $e',
              );
            }
          },
          onStartTrip: (SmartTripTicket ticket) async {
            final String resolvedBookingId =
                (ticket.bookingId != null && ticket.bookingId!.isNotEmpty)
                ? ticket.bookingId!
                : args.bookingId;
            try {
              await services.apiClient.post<dynamic>(
                '/tickets/validate',
                data: <String, dynamic>{
                  if (ticket.id.isNotEmpty) 'ticket_id': ticket.id,
                  if (ticket.ticketNumber.isNotEmpty)
                    'ticket_number': ticket.ticketNumber,
                  if (resolvedBookingId.isNotEmpty)
                    'booking_id': resolvedBookingId,
                  if (ticket.bookingSeatId != null &&
                      ticket.bookingSeatId!.isNotEmpty)
                    'booking_seat_id': ticket.bookingSeatId,
                  if (ticket.bookingReference.isNotEmpty)
                    'booking_reference': ticket.bookingReference,
                },
              );
              return ticket.copyWith(status: 'used');
            } catch (error) {
              final String raw = error.toString();
              final String low = raw.toLowerCase();
              if (low.contains('409') ||
                  low.contains('already used') ||
                  low.contains('used')) {
                throw Exception('409: This ticket has already been used.');
              }
              if (low.contains('403') ||
                  low.contains('not authorized') ||
                  low.contains('forbidden')) {
                throw Exception(
                  '403: You are not authorized to validate this ticket.',
                );
              }
              if (low.contains('404') || low.contains('not found')) {
                throw Exception('404: Ticket not found.');
              }
              throw Exception('Validation failed: $raw');
            }
          },
        );
      },
    },
  );

  runApp(const SmartTripApp());
}

void _configureSystemUI() {
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0xFFF7F9FC),
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarContrastEnforced: false,
    ),
  );
}

class SmartTripApp extends StatelessWidget {
  const SmartTripApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: AppLanguageController.localeNotifier,
      builder: (BuildContext context, Locale locale, _) {
        return MaterialApp(
          title: AppConfig.appName,
          debugShowCheckedModeBanner: false,
          locale: locale,
          supportedLocales: AppLanguageController.supportedLanguages
              .map((LanguageOption item) => item.locale)
              .toList(growable: false),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            _FallbackMaterialLocalizationsDelegate(),
            _FallbackCupertinoLocalizationsDelegate(),
            GlobalWidgetsLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.system,
          initialRoute: AppRoutes.splash,
          onGenerateRoute: AppRouter.onGenerateRoute,
          onUnknownRoute: AppRouter.onUnknownRoute,
        );
      },
    );
  }
}

abstract final class AppTheme {
  AppTheme._();

  static const Color brandColor = Color(0xFF176B50);
  static const Color brandDarkColor = Color(0xFF104B3A);
  static const Color accentColor = Color(0xFFE8A23B);

  static const Color lightBackground = Color(0xFFF7F9FC);
  static const Color darkBackground = Color(0xFF101714);

  static const double _smallRadius = 10;
  static const double _mediumRadius = 16;
  static const double _largeRadius = 24;

  static ThemeData get lightTheme => _buildTheme(
    brightness: Brightness.light,
    backgroundColor: lightBackground,
  );

  static ThemeData get darkTheme =>
      _buildTheme(brightness: Brightness.dark, backgroundColor: darkBackground);

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color backgroundColor,
  }) {
    final bool isDark = brightness == Brightness.dark;

    final ColorScheme colorScheme =
        ColorScheme.fromSeed(
          seedColor: brandColor,
          brightness: brightness,
        ).copyWith(
          primary: isDark ? const Color(0xFF79D7B0) : brandColor,
          secondary: accentColor,
          surface: isDark ? const Color(0xFF19221E) : Colors.white,
        );

    final BorderRadius smallRadius = BorderRadius.circular(_smallRadius);
    final BorderRadius mediumRadius = BorderRadius.circular(_mediumRadius);
    final BorderRadius largeRadius = BorderRadius.circular(_largeRadius);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: backgroundColor,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: backgroundColor,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        scrolledUnderElevation: 1,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        elevation: isDark ? 0 : 1,
        shadowColor: Colors.black.withValues(alpha: 0.05),
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: mediumRadius,
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(
              alpha: isDark ? 0.35 : 0.55,
            ),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? colorScheme.surface : const Color(0xFFF2F5F7),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: mediumRadius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: mediumRadius,
          borderSide: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: mediumRadius,
          borderSide: BorderSide(color: colorScheme.primary, width: 1.7),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: mediumRadius,
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: mediumRadius,
          borderSide: BorderSide(color: colorScheme.error, width: 1.7),
        ),
        labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
        hintStyle: TextStyle(
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          minimumSize: const Size(48, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: smallRadius),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: smallRadius),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          side: BorderSide(color: colorScheme.outlineVariant),
          shape: RoundedRectangleBorder(borderRadius: smallRadius),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colorScheme.surfaceContainerHighest,
        selectedColor: colorScheme.primaryContainer,
        disabledColor: colorScheme.surfaceContainerLow,
        labelStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant.withValues(alpha: 0.65),
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? const Color(0xFF29332E)
            : const Color(0xFF202A25),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
        shape: RoundedRectangleBorder(borderRadius: smallRadius),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        selectedItemColor: colorScheme.primary,
        unselectedItemColor: colorScheme.onSurfaceVariant,
        type: BottomNavigationBarType.fixed,
        elevation: 2,
        selectedLabelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        elevation: 0,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((
          Set<WidgetState> states,
        ) {
          return TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          );
        }),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorScheme.primary,
        linearTrackColor: colorScheme.primary.withValues(alpha: 0.12),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        shape: RoundedRectangleBorder(borderRadius: smallRadius),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 0 : 8,
        shape: RoundedRectangleBorder(borderRadius: largeRadius),
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: TextStyle(
          color: colorScheme.onSurfaceVariant,
          fontSize: 14,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        modalBackgroundColor: colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(_largeRadius),
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF35413A) : const Color(0xFF26352D),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 12),
      ),
      iconTheme: IconThemeData(color: colorScheme.onSurfaceVariant, size: 24),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _openLoginScreen();
  }

  Future<void> _openLoginScreen() async {
    await Future<void>.delayed(const Duration(milliseconds: 1200));

    if (!mounted) return;

    Navigator.of(context).pushReplacementNamed(AppRoutes.login);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final AppLocalizations? l10n = AppLocalizations.of(context);

    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const <Color>[
                    Color(0xFF101714),
                    Color(0xFF173B2D),
                    Color(0xFF101714),
                  ]
                : const <Color>[
                    Color(0xFF176B50),
                    Color(0xFF218664),
                    Color(0xFF104B3A),
                  ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                        width: 1,
                      ),
                    ),
                    child: const Icon(
                      Icons.directions_bus_rounded,
                      color: Colors.white,
                      size: 66,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    l10n?.appTitle ?? 'SmartTrip Ethiopia',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Intercity Bus Booking & Live Trip Info',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 36),
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.8,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        colors.onPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
