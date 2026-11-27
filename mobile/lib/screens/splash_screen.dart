import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// SmartTrip Ethiopia — professional application splash screen.
///
/// Features:
/// - Animated brand identity.
/// - Responsive layout for different screen sizes.
/// - Reduced-motion accessibility support.
/// - Safe, single-execution navigation.
/// - Proper animation-controller and timer disposal.
///
/// The splash screen does not make API requests.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _minimumDisplayDuration = Duration(milliseconds: 2400);

  static const Duration _animationDuration = Duration(milliseconds: 1400);

  static const Color _navy = Color(0xFF0B1739);
  static const Color _blue = Color(0xFF1769FF);
  static const Color _cyan = Color(0xFF35D5E8);
  static const Color _mutedWhite = Color(0xFFDCE8FF);

  late final AnimationController _animationController;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoOpacity;
  late final Animation<double> _contentOpacity;
  late final Animation<Offset> _contentSlide;

  final Stopwatch _stopwatch = Stopwatch();

  Timer? _navigationTimer;

  bool _reduceMotion = false;
  bool _splashStarted = false;
  bool _navigationStarted = false;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(
      vsync: this,
      duration: _animationDuration,
    );

    _logoScale = Tween<double>(begin: 0.78, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutBack),
    );

    _logoOpacity = CurvedAnimation(
      parent: _animationController,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
    );

    _contentOpacity = CurvedAnimation(
      parent: _animationController,
      curve: const Interval(0.28, 1.0, curve: Curves.easeIn),
    );

    _contentSlide =
        Tween<Offset>(begin: const Offset(0, 0.12), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _animationController,
            curve: const Interval(0.25, 1.0, curve: Curves.easeOutCubic),
          ),
        );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Read inherited accessibility settings in the correct lifecycle method.
    final shouldReduceMotion = MediaQuery.of(context).disableAnimations;

    _reduceMotion = shouldReduceMotion;

    // Start the splash experience only once.
    if (!_splashStarted) {
      _splashStarted = true;
      _startSplashExperience();
    } else if (_reduceMotion &&
        !_navigationStarted &&
        _animationController.value < 1.0) {
      // Respect a reduced-motion preference if it changes while visible.
      _animationController.value = 1.0;
    }
  }

  Future<void> _startSplashExperience() async {
    _stopwatch.start();

    if (_reduceMotion) {
      _animationController.value = 1.0;
    } else {
      await _animationController.forward();
    }

    if (!mounted || _navigationStarted) return;

    final remainingDuration = _minimumDisplayDuration - _stopwatch.elapsed;

    if (remainingDuration > Duration.zero) {
      _navigationTimer = Timer(remainingDuration, _navigateToHome);
    } else {
      _navigateToHome();
    }
  }

  void _navigateToHome() {
    if (!mounted || _navigationStarted) return;

    _navigationStarted = true;
    _navigationTimer?.cancel();
    _navigationTimer = null;

    // The /home route must be registered in the application router.
    Navigator.of(context).pushReplacementNamed('/home');
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _stopwatch.stop();
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final reducedMotion = mediaQuery.disableAnimations;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: _navy,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: _navy,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF101F49), _navy, Color(0xFF071129)],
            ),
          ),
          child: Stack(
            children: [
              const Positioned(
                top: -115,
                right: -100,
                child: _DecorativeOrb(size: 300, color: _blue, opacity: 0.12),
              ),
              const Positioned(
                bottom: -145,
                left: -115,
                child: _DecorativeOrb(size: 330, color: _cyan, opacity: 0.08),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 28,
                            vertical: 20,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              const SizedBox(height: 12),

                              // Animated application logo.
                              FadeTransition(
                                opacity: reducedMotion
                                    ? const AlwaysStoppedAnimation(1.0)
                                    : _logoOpacity,
                                child: ScaleTransition(
                                  scale: reducedMotion
                                      ? const AlwaysStoppedAnimation(1.0)
                                      : _logoScale,
                                  child: const _SmartTripBrandMark(),
                                ),
                              ),

                              const SizedBox(height: 32),

                              // Product name and introduction.
                              FadeTransition(
                                opacity: reducedMotion
                                    ? const AlwaysStoppedAnimation(1.0)
                                    : _contentOpacity,
                                child: SlideTransition(
                                  position: reducedMotion
                                      ? const AlwaysStoppedAnimation(
                                          Offset.zero,
                                        )
                                      : _contentSlide,
                                  child: const _BrandIntroduction(),
                                ),
                              ),

                              const SizedBox(height: 32),

                              // Loading indicator and footer.
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FadeTransition(
                                    opacity: reducedMotion
                                        ? const AlwaysStoppedAnimation(1.0)
                                        : _contentOpacity,
                                    child: const _LoadingIndicator(),
                                  ),
                                  const SizedBox(height: 22),
                                  const Text(
                                    'MADE FOR YOUR JOURNEY',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: _mutedWhite,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 2.4,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Primary SmartTrip Ethiopia brand mark.
class _SmartTripBrandMark extends StatelessWidget {
  const _SmartTripBrandMark();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'SmartTrip Ethiopia logo',
      image: true,
      child: Container(
        width: 126,
        height: 126,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(38),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF3587FF), Color(0xFF1555E8), Color(0xFF1042B5)],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.24),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1769FF).withValues(alpha: 0.32),
              blurRadius: 42,
              spreadRadius: 2,
              offset: const Offset(0, 15),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              top: 15,
              right: 16,
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: Colors.white.withValues(alpha: 0.88),
              ),
            ),
            const Icon(Icons.explore_rounded, size: 70, color: Colors.white),
            Positioned(
              bottom: 20,
              right: 21,
              child: Container(
                width: 27,
                height: 27,
                decoration: BoxDecoration(
                  color: const Color(0xFF35D5E8),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
                child: const Icon(
                  Icons.navigation_rounded,
                  size: 15,
                  color: Color(0xFF0B1739),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Product name, location identity, and value proposition.
class _BrandIntroduction extends StatelessWidget {
  const _BrandIntroduction();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RichText(
          textAlign: TextAlign.center,
          text: const TextSpan(
            style: TextStyle(
              fontFamily: 'Roboto',
              fontSize: 35,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.5,
              height: 1.15,
            ),
            children: [
              TextSpan(
                text: 'Smart',
                style: TextStyle(color: Colors.white),
              ),
              TextSpan(
                text: 'Trip',
                style: TextStyle(color: Color(0xFF54C9FF)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white.withValues(alpha: 0.13)),
          ),
          child: const Text(
            'ETHIOPIA',
            style: TextStyle(
              color: Color(0xFFBFD8FF),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 3.6,
            ),
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'Your journey. Simplified.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Discover destinations, explore trips,\nand travel with confidence.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(0xFFB4C3E1),
            fontSize: 14,
            height: 1.7,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }
}

/// Lightweight progress indicator without third-party dependencies.
class _LoadingIndicator extends StatelessWidget {
  const _LoadingIndicator();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Preparing SmartTrip',
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              valueColor: AlwaysStoppedAnimation(Color(0xFF54C9FF)),
              backgroundColor: Color(0x1FFFFFFF),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Preparing your experience...',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFFB4C3E1),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Decorative background element that does not intercept input.
class _DecorativeOrb extends StatelessWidget {
  const _DecorativeOrb({
    required this.size,
    required this.color,
    required this.opacity,
  });

  final double size;
  final Color color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: opacity),
          ),
        ),
      ),
    );
  }
}
