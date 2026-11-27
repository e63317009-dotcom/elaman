import 'package:flutter/material.dart';

/// SmartTrip Ethiopia — Passenger onboarding experience.
///
/// Features:
/// - Three introductory pages.
/// - Responsive mobile layouts.
/// - Animated page transitions and indicators.
/// - Skip, back, next, and get-started actions.
/// - Accessible labels and scalable text layout.
/// - Optional callback for integration with the application router.
///
/// No additional packages are required.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.onGetStarted});

  /// Supply this callback when the application uses a centralized router.
  ///
  /// If omitted, the screen navigates to the named route '/login'.
  final VoidCallback? onGetStarted;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const Color _primary = Color(0xFF087F8C);
  static const Color _primaryDark = Color(0xFF07545B);
  static const Color _accent = Color(0xFFFFB547);
  static const Color _background = Color(0xFFF7FAFC);
  static const Color _textPrimary = Color(0xFF142B3B);
  static const Color _textSecondary = Color(0xFF687987);

  final PageController _pageController = PageController();

  int _currentPage = 0;

  static const List<_OnboardingPage> _pages = [
    _OnboardingPage(
      eyebrow: 'TRAVEL SMARTER',
      title: 'Your journey,\nmade simple.',
      description:
          'Discover routes, explore available bus trips, '
          'and plan your journey across Ethiopia '
          'from one convenient place.',
      icon: Icons.travel_explore_rounded,
      illustration: _IllustrationType.discover,
    ),
    _OnboardingPage(
      eyebrow: 'BOOK WITH CONFIDENCE',
      title: 'Your seat.\nYour choice.',
      description:
          'Find a suitable departure, review trip details, '
          'and reserve your seat without the stress '
          'of searching for paper tickets.',
      icon: Icons.event_seat_rounded,
      illustration: _IllustrationType.booking,
    ),
    _OnboardingPage(
      eyebrow: 'TRAVEL WITH PEACE OF MIND',
      title: 'Every trip,\none smart ticket.',
      description:
          'Keep your booking information close at hand '
          'and access your digital ticket whenever '
          'you need it.',
      icon: Icons.confirmation_number_rounded,
      illustration: _IllustrationType.ticket,
    ),
  ];

  bool get _isLastPage => _currentPage == _pages.length - 1;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    if (page < 0 || page >= _pages.length) return;

    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeInOutCubic,
    );
  }

  void _nextPage() {
    if (_isLastPage) {
      _finishOnboarding();
      return;
    }

    _goToPage(_currentPage + 1);
  }

  void _finishOnboarding() {
    if (widget.onGetStarted != null) {
      widget.onGetStarted!.call();
      return;
    }

    Navigator.of(context).pushReplacementNamed('/login');
  }

  void _skipOnboarding() {
    _goToPage(_pages.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    final isCompact = media.height < 700;
    final isWide = media.width >= 600;

    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: isWide ? 36 : 24),
              child: Column(
                children: [
                  _buildHeader(),
                  Expanded(
                    child: PageView.builder(
                      controller: _pageController,
                      itemCount: _pages.length,
                      physics: const ClampingScrollPhysics(),
                      onPageChanged: (index) {
                        if (!mounted) return;
                        setState(() => _currentPage = index);
                      },
                      itemBuilder: (context, index) {
                        return _buildPage(_pages[index], isCompact: isCompact);
                      },
                    ),
                  ),
                  _buildFooter(isCompact: isCompact),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: _primary,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: _primary.withValues(alpha: 0.18),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: const Icon(
              Icons.directions_bus_rounded,
              color: Colors.white,
              size: 25,
            ),
          ),
          const SizedBox(width: 11),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SmartTrip',
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                Text(
                  'ETHIOPIA',
                  style: TextStyle(
                    color: _primary,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.4,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _isLastPage ? null : _skipOnboarding,
            style: TextButton.styleFrom(
              foregroundColor: _textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            child: Text(
              _isLastPage ? 'Step 3 of 3' : 'Skip',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPage(_OnboardingPage page, {required bool isCompact}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final illustrationHeight =
            (constraints.maxHeight * (isCompact ? 0.37 : 0.43)).clamp(
              190.0,
              330.0,
            );

        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: illustrationHeight,
                  child: _buildIllustration(page),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: _primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    page.eyebrow,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _primaryDark,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  page.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: isCompact ? 31 : 37,
                    height: 1.12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.1,
                  ),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 390),
                  child: Text(
                    page.description,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _textSecondary,
                      fontSize: 15,
                      height: 1.75,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildIllustration(_OnboardingPage page) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);

        return Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              top: size.height * 0.08,
              right: size.width * 0.05,
              child: _decorativeCircle(54, _accent),
            ),
            Positioned(
              top: size.height * 0.15,
              left: size.width * 0.07,
              child: _decorativeCircle(22, _primary.withValues(alpha: 0.15)),
            ),
            Positioned(
              bottom: size.height * 0.12,
              right: size.width * 0.10,
              child: _decorativeCircle(30, const Color(0xFFBDEBE3)),
            ),
            Container(
              width: size.width * 0.80,
              height: size.height * 0.79,
              decoration: BoxDecoration(
                color: const Color(0xFFE6F4F3),
                borderRadius: BorderRadius.circular(42),
                border: Border.all(color: Colors.white, width: 5),
              ),
            ),
            Positioned(
              left: size.width * 0.11,
              bottom: size.height * 0.19,
              child: _floatingBadge(
                icon: Icons.verified_rounded,
                label: 'Travel smarter',
              ),
            ),
            Positioned(
              right: size.width * 0.09,
              top: size.height * 0.18,
              child: _floatingIcon(page.icon),
            ),
            Center(child: _buildMainArtwork(page.illustration)),
          ],
        );
      },
    );
  }

  Widget _buildMainArtwork(_IllustrationType type) {
    switch (type) {
      case _IllustrationType.discover:
        return _buildDiscoverArtwork();
      case _IllustrationType.booking:
        return _buildBookingArtwork();
      case _IllustrationType.ticket:
        return _buildTicketArtwork();
    }
  }

  Widget _buildDiscoverArtwork() {
    return Container(
      width: 176,
      height: 190,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: _primary.withValues(alpha: 0.12),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 16,
            child: Container(
              width: 138,
              height: 138,
              decoration: BoxDecoration(
                color: const Color(0xFFF0F8F7),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: 27,
                    top: 20,
                    child: Icon(
                      Icons.route_rounded,
                      size: 82,
                      color: _primary.withValues(alpha: 0.22),
                    ),
                  ),
                  const Icon(
                    Icons.location_on_rounded,
                    size: 75,
                    color: _primary,
                  ),
                  const Positioned(
                    bottom: 22,
                    right: 24,
                    child: Icon(Icons.circle, size: 11, color: _accent),
                  ),
                ],
              ),
            ),
          ),
          const Positioned(
            bottom: 13,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.near_me_rounded, size: 15, color: _primary),
                SizedBox(width: 6),
                Text(
                  'Find your route',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookingArtwork() {
    return Container(
      width: 186,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: _primary.withValues(alpha: 0.12),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Row(
            children: [
              Icon(Icons.directions_bus_rounded, color: _primary, size: 23),
              SizedBox(width: 8),
              Text(
                'Choose your seat',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: _textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          for (int row = 0; row < 3; row++) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (int col = 0; col < 2; col++) ...[
                  _seat(
                    selected: row == 1 && col == 0,
                    unavailable: row == 0 && col == 1,
                  ),
                  if (col == 0) const SizedBox(width: 9),
                ],
                const SizedBox(width: 27),
                for (int col = 0; col < 2; col++) ...[
                  _seat(
                    selected: row == 2 && col == 1,
                    unavailable: row == 1 && col == 1,
                  ),
                  if (col == 0) const SizedBox(width: 9),
                ],
              ],
            ),
            if (row != 2) const SizedBox(height: 9),
          ],
          const SizedBox(height: 15),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_circle_rounded, color: _primary, size: 14),
              SizedBox(width: 5),
              Text(
                'Your seat, your choice',
                style: TextStyle(
                  fontSize: 10,
                  color: _textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _seat({bool selected = false, bool unavailable = false}) {
    final Color color = selected
        ? _primary
        : unavailable
        ? const Color(0xFFE2E8ED)
        : const Color(0xFFD5F0EA);

    return Container(
      width: 25,
      height: 25,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: selected ? _primaryDark : Colors.transparent,
          width: 1.3,
        ),
      ),
      child: selected
          ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
          : null,
    );
  }

  Widget _buildTicketArtwork() {
    return Container(
      width: 190,
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: _primary.withValues(alpha: 0.12),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 55,
            height: 55,
            decoration: BoxDecoration(
              color: const Color(0xFFE4F5F0),
              borderRadius: BorderRadius.circular(17),
            ),
            child: const Icon(
              Icons.confirmation_number_rounded,
              color: _primary,
              size: 32,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'DIGITAL TICKET',
            style: TextStyle(
              color: _primary,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 15),
          const Row(
            children: [
              Expanded(
                child: _TicketLocation(
                  city: 'Departure',
                  icon: Icons.trip_origin_rounded,
                ),
              ),
              Icon(Icons.arrow_forward_rounded, color: _accent, size: 20),
              Expanded(
                child: _TicketLocation(
                  city: 'Destination',
                  icon: Icons.location_on_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          const Divider(color: Color(0xFFE8EEF1), height: 1),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (int i = 0; i < 19; i++)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1.1),
                  width: i % 4 == 0 ? 3 : 1.5,
                  height: 27,
                  color: i % 3 == 0 ? _primaryDark : _textPrimary,
                ),
            ],
          ),
          const SizedBox(height: 5),
          const Text(
            'YOUR JOURNEY, ORGANIZED',
            style: TextStyle(
              color: _textSecondary,
              fontSize: 8,
              letterSpacing: 1,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _floatingIcon(IconData icon) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: _primary.withValues(alpha: 0.10),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Icon(icon, color: _primary, size: 25),
    );
  }

  Widget _floatingBadge({required IconData icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: _textPrimary.withValues(alpha: 0.08),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _primary, size: 17),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(
              color: _textPrimary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _decorativeCircle(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  Widget _buildFooter({required bool isCompact}) {
    return Padding(
      padding: EdgeInsets.only(top: 12, bottom: isCompact ? 12 : 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            label:
                'Onboarding page ${_currentPage + 1} of '
                '${_pages.length}',
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_pages.length, (index) {
                final selected = index == _currentPage;

                return GestureDetector(
                  onTap: () => _goToPage(index),
                  child: Container(
                    width: selected ? 29 : 8,
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: selected ? _primary : const Color(0xFFD7E2E7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 25),
          Row(
            children: [
              if (_currentPage > 0)
                SizedBox(
                  width: 54,
                  height: 54,
                  child: OutlinedButton(
                    onPressed: () => _goToPage(_currentPage - 1),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _primary,
                      side: const BorderSide(color: Color(0xFFD9E6E9)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(17),
                      ),
                      padding: EdgeInsets.zero,
                    ),
                    child: const Icon(Icons.arrow_back_rounded, size: 21),
                  ),
                )
              else
                const SizedBox(width: 54),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: FilledButton(
                    onPressed: _nextPage,
                    style: FilledButton.styleFrom(
                      backgroundColor: _primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(17),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _isLastPage ? 'Get Started' : 'Continue',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(
                          _isLastPage
                              ? Icons.arrow_forward_rounded
                              : Icons.chevron_right_rounded,
                          size: 21,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'SMARTER TRAVEL. BETTER JOURNEYS.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _textSecondary,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

enum _IllustrationType { discover, booking, ticket }

class _OnboardingPage {
  const _OnboardingPage({
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.icon,
    required this.illustration,
  });

  final String eyebrow;
  final String title;
  final String description;
  final IconData icon;
  final _IllustrationType illustration;
}

class _TicketLocation extends StatelessWidget {
  const _TicketLocation({required this.city, required this.icon});

  final String city;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, color: const Color(0xFF087F8C), size: 19),
        const SizedBox(height: 5),
        Text(
          city,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFF142B3B),
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
