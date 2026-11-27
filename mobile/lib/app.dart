/// SmartTrip Ethiopia
/// Root application configuration.
///
/// Responsibilities:
/// - Material 3 application setup.
/// - Dynamic multi-language localization (English, Amharic, Afaan Oromoo, Tigrigna).
/// - Light and dark theme integration.
/// - Centralized route management.
/// - Initial route configuration.
/// - Global application behavior.

library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'core/app_config.dart';
import 'core/app_router.dart';
import 'core/app_services.dart';
import 'core/theme.dart';
import 'l10n/app_localizations.dart';
import 'main.dart' show AppLanguageController;

/// Root widget of the SmartTrip Ethiopia mobile application.
class SmartTripApp extends StatefulWidget {
  const SmartTripApp({super.key, this.languageController});

  /// Optional externally provided language controller for testing or DI.
  final AppLanguageController? languageController;

  @override
  State<SmartTripApp> createState() => _SmartTripAppState();
}

class _SmartTripAppState extends State<SmartTripApp> {
  Timer? _localeSyncTimer;
  Locale? _lastObservedLocale;

  AppLanguageController? _resolveLanguageController() {
    if (widget.languageController != null) {
      return widget.languageController;
    }

    try {
      final dynamic services = AppServices.instance;
      final Object? candidate = services.languageController;
      if (candidate is AppLanguageController) {
        return candidate;
      }
    } catch (_) {
      // Fallback gracefully when controller is not on AppServices.instance.
    }

    return null;
  }

  Locale? _extractLocale(AppLanguageController? controller) {
    if (controller == null) return null;

    try {
      final dynamic dyn = controller;
      final Object? raw = dyn.locale ?? dyn.currentLocale ?? dyn.languageCode;
      if (raw is Locale) {
        return raw;
      }
      if (raw is String && raw.trim().isNotEmpty) {
        return Locale(raw.trim());
      }
    } catch (_) {
      // Ignore if getter name differs and allow MaterialApp fallback.
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final AppLanguageController? controller = _resolveLanguageController();
    _lastObservedLocale = _extractLocale(controller);

    if (controller is! Listenable) {
      _localeSyncTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        final Locale? current = _extractLocale(_resolveLanguageController());
        if (current?.languageCode != _lastObservedLocale?.languageCode) {
          setState(() {
            _lastObservedLocale = current;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _localeSyncTimer?.cancel();
    super.dispose();
  }

  Widget _buildMaterialApp(
    BuildContext context, {
    required Locale? locale,
    required AppLanguageController? controller,
  }) {
    return MaterialApp(
      onGenerateTitle: (BuildContext localizedContext) {
        final AppLocalizations? l10n = AppLocalizations.of(localizedContext);
        return l10n?.appTitle ?? AppConfig.appName;
      },
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      localeResolutionCallback:
          (Locale? deviceLocale, Iterable<Locale> supportedLocales) {
            if (locale != null) {
              for (final Locale supported in supportedLocales) {
                if (supported.languageCode == locale.languageCode) {
                  return supported;
                }
              }
              return locale;
            }

            if (deviceLocale != null) {
              for (final Locale supported in supportedLocales) {
                if (supported.languageCode == deviceLocale.languageCode) {
                  return supported;
                }
              }
            }

            return const Locale('en');
          },
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.light,
      initialRoute: AppRoutes.splash,
      onGenerateRoute: AppRouter.onGenerateRoute,
      onUnknownRoute: AppRouter.onUnknownRoute,
      themeAnimationDuration: const Duration(milliseconds: 250),
      themeAnimationCurve: Curves.easeInOut,
      builder: (BuildContext shellContext, Widget? child) {
        return _ApplicationShell(child: child ?? const SizedBox.shrink());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLanguageController? controller = _resolveLanguageController();

    if (controller is Listenable) {
      final Listenable listenable = controller as Listenable;
      return ListenableBuilder(
        listenable: listenable,
        builder: (BuildContext context, _) {
          final Locale? activeLocale = _extractLocale(controller);
          return _buildMaterialApp(
            context,
            locale: activeLocale,
            controller: controller,
          );
        },
      );
    }

    return _buildMaterialApp(
      context,
      locale: _extractLocale(controller),
      controller: controller,
    );
  }
}

/// Provides shared behavior around application routes.
class _ApplicationShell extends StatelessWidget {
  const _ApplicationShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: child,
    );
  }
}
