import 'package:flutter/material.dart';

/// SmartTrip Ethiopia — Professional transport search screen.
///
/// This screen handles:
/// - Origin and destination selection
/// - Route swapping and validation
/// - Travel date selection
/// - Passenger count selection
/// - Popular Ethiopian destinations
/// - Recent searches
/// - A backend-ready search callback
///
/// Connect [onSearch] to your FastAPI repository/service to retrieve
/// real bus schedules, prices, seats, and availability.

typedef TripSearchCallback = Future<void> Function(TripSearchRequest request);

@immutable
class TripSearchRequest {
  const TripSearchRequest({
    required this.origin,
    required this.destination,
    required this.travelDate,
    required this.passengers,
  });

  final String origin;
  final String destination;
  final DateTime travelDate;
  final int passengers;

  Map<String, dynamic> toJson() {
    return {
      'origin': origin,
      'destination': destination,
      'travel_date':
          '${travelDate.year.toString().padLeft(4, '0')}-'
          '${travelDate.month.toString().padLeft(2, '0')}-'
          '${travelDate.day.toString().padLeft(2, '0')}',
      'passengers': passengers,
    };
  }
}

class SmartTripSearchScreen extends StatefulWidget {
  const SmartTripSearchScreen({
    super.key,
    this.onSearch,
    this.initialOrigin = 'Injibara',
    this.initialDestination = 'Addis Ababa',
    this.initialPassengers = 1,
  });

  final TripSearchCallback? onSearch;
  final String initialOrigin;
  final String initialDestination;
  final int initialPassengers;

  @override
  State<SmartTripSearchScreen> createState() => _SmartTripSearchScreenState();
}

class _SmartTripSearchScreenState extends State<SmartTripSearchScreen> {
  static const Color _primary = Color(0xFF087F5B);
  static const Color _primaryDark = Color(0xFF075B43);
  static const Color _background = Color(0xFFF5F8F6);
  static const Color _text = Color(0xFF172B24);
  static const Color _muted = Color(0xFF77847D);

  static const List<String> _destinations = [
    'Addis Ababa',
    'Injibara',
    'Bahir Dar',
    'Gondar',
    'Debre Markos',
    'Dessie',
    'Hawassa',
    'Adama',
    'Jimma',
    'Dire Dawa',
    'Harar',
    'Mekelle',
    'Arba Minch',
    'Woldia',
    'Debre Birhan',
    'Finote Selam',
  ];

  static const List<_PopularRoute> _popularRoutes = [
    _PopularRoute(
      origin: 'Injibara',
      destination: 'Addis Ababa',
      subtitle: 'A popular intercity journey',
      icon: Icons.location_city_rounded,
    ),
    _PopularRoute(
      origin: 'Bahir Dar',
      destination: 'Addis Ababa',
      subtitle: 'Travel to the capital',
      icon: Icons.directions_bus_rounded,
    ),
    _PopularRoute(
      origin: 'Injibara',
      destination: 'Bahir Dar',
      subtitle: 'Explore the Amhara region',
      icon: Icons.landscape_rounded,
    ),
  ];

  late String _origin;
  late String _destination;
  late DateTime _travelDate;
  late int _passengers;

  final List<TripSearchRequest> _recentSearches = [];
  bool _isSearching = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();

    _origin = widget.initialOrigin;
    _destination = widget.initialDestination;
    _travelDate = DateUtils.dateOnly(DateTime.now());
    _passengers = widget.initialPassengers.clamp(1, 9);
  }

  String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  String _formatShortDate(DateTime date) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return '${weekdays[date.weekday - 1]}, '
        '${months[date.month - 1]} ${date.day}';
  }

  Future<void> _selectLocation({required bool isOrigin}) async {
    final currentValue = isOrigin ? _origin : _destination;
    final controller = TextEditingController();

    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final query = controller.text.trim().toLowerCase();
            final filtered = _destinations
                .where((city) => city.toLowerCase().contains(query))
                .toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.78,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCE4DE),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: const Color(0xFFE8F5EE),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              isOrigin
                                  ? Icons.trip_origin_rounded
                                  : Icons.location_on_rounded,
                              color: _primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isOrigin
                                      ? 'Choose origin'
                                      : 'Choose destination',
                                  style: const TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: _text,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                const Text(
                                  'Select a city in Ethiopia',
                                  style: TextStyle(color: _muted, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: TextField(
                        controller: controller,
                        autofocus: true,
                        onChanged: (_) => setSheetState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Search city...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          filled: true,
                          fillColor: _background,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('No matching city found.'))
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                              itemCount: filtered.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final city = filtered[index];
                                final isSelected = city == currentValue;

                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 4,
                                  ),
                                  leading: CircleAvatar(
                                    backgroundColor: isSelected
                                        ? const Color(0xFFE1F3E8)
                                        : const Color(0xFFF0F3F1),
                                    child: Icon(
                                      Icons.location_on_outlined,
                                      color: isSelected ? _primary : _muted,
                                    ),
                                  ),
                                  title: Text(
                                    city,
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: _text,
                                    ),
                                  ),
                                  trailing: isSelected
                                      ? const Icon(
                                          Icons.check_circle_rounded,
                                          color: _primary,
                                        )
                                      : const Icon(
                                          Icons.arrow_forward_ios_rounded,
                                          size: 15,
                                          color: _muted,
                                        ),
                                  onTap: () =>
                                      Navigator.pop(sheetContext, city),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    controller.dispose();

    if (selected == null || !mounted) return;

    setState(() {
      if (isOrigin) {
        _origin = selected;
        if (_origin == _destination) {
          _errorMessage = 'Origin and destination must be different.';
        } else {
          _errorMessage = null;
        }
      } else {
        _destination = selected;
        if (_origin == _destination) {
          _errorMessage = 'Origin and destination must be different.';
        } else {
          _errorMessage = null;
        }
      }
    });
  }

  void _swapLocations() {
    setState(() {
      final previousOrigin = _origin;
      _origin = _destination;
      _destination = previousOrigin;
      _errorMessage = null;
    });
  }

  Future<void> _selectDate() async {
    final now = DateUtils.dateOnly(DateTime.now());

    final selectedDate = await showDatePicker(
      context: context,
      initialDate: _travelDate.isBefore(now) ? now : _travelDate,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'SELECT YOUR TRAVEL DATE',
      cancelText: 'CANCEL',
      confirmText: 'CONFIRM',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: _primary,
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: _text,
            ),
          ),
          child: child!,
        );
      },
    );

    if (selectedDate == null || !mounted) return;

    setState(() {
      _travelDate = DateUtils.dateOnly(selectedDate);
      _errorMessage = null;
    });
  }

  void _changePassengers(int change) {
    setState(() {
      _passengers = (_passengers + change).clamp(1, 9);
      _errorMessage = null;
    });
  }

  Future<void> _submitSearch() async {
    FocusScope.of(context).unfocus();

    if (_origin.trim().isEmpty || _destination.trim().isEmpty) {
      setState(() => _errorMessage = 'Please select both cities.');
      return;
    }

    if (_origin == _destination) {
      setState(() {
        _errorMessage = 'Origin and destination must be different.';
      });
      return;
    }

    if (_travelDate.isBefore(DateUtils.dateOnly(DateTime.now()))) {
      setState(() => _errorMessage = 'Please select today or a future date.');
      return;
    }

    final request = TripSearchRequest(
      origin: _origin,
      destination: _destination,
      travelDate: _travelDate,
      passengers: _passengers,
    );

    setState(() {
      _errorMessage = null;
      _isSearching = true;
    });

    try {
      if (widget.onSearch == null) {
        // The UI is ready, but real search results require a backend callback.
        if (!mounted) return;

        setState(() {
          _errorMessage =
              'Search UI is ready. Connect the FastAPI search service '
              'to retrieve real bus schedules.';
        });
        return;
      }

      await widget.onSearch!(request);

      if (!mounted) return;

      setState(() {
        _recentSearches.removeWhere(
          (item) =>
              item.origin == request.origin &&
              item.destination == request.destination &&
              DateUtils.isSameDay(item.travelDate, request.travelDate) &&
              item.passengers == request.passengers,
        );
        _recentSearches.insert(0, request);

        if (_recentSearches.length > 5) {
          _recentSearches.removeLast();
        }
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _errorMessage = 'Unable to search trips. Please try again.';
      });

      debugPrint('SmartTrip search error: $error');
    } finally {
      if (mounted) {
        setState(() => _isSearching = false);
      }
    }
  }

  void _applyRoute(String origin, String destination) {
    setState(() {
      _origin = origin;
      _destination = destination;
      _errorMessage = null;
    });

    _submitSearch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(child: _buildHeader()),
            SliverToBoxAdapter(child: _buildSearchCard()),
            SliverToBoxAdapter(child: _buildQuickFeatures()),
            SliverToBoxAdapter(child: _buildPopularRoutes()),
            if (_recentSearches.isNotEmpty)
              SliverToBoxAdapter(child: _buildRecentSearches()),
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 34),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_primaryDark, _primary, Color(0xFF19A875)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.2),
                  ),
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
                      'SmartTrip Ethiopia',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Travel smarter. Travel confidently.',
                      style: TextStyle(color: Color(0xFFD8F4E5), fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.explore_outlined,
                  color: Colors.white,
                  size: 21,
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
          const Text(
            'Where will you\ngo next?',
            style: TextStyle(
              fontSize: 31,
              height: 1.12,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Discover routes across Ethiopia and plan your journey.',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: Color(0xFFE1F5E9),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchCard() {
    return Transform.translate(
      offset: const Offset(0, -19),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFEAF0EC)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF174B35).withValues(alpha: 0.08),
                blurRadius: 24,
                offset: const Offset(0, 9),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Plan your journey',
                      style: TextStyle(
                        color: _text,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE9F6EE),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 13,
                          color: _primary,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Easy booking',
                          style: TextStyle(
                            color: _primaryDark,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _buildLocationSelector(),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _buildTravelOption(
                      icon: Icons.calendar_month_rounded,
                      label: 'TRAVEL DATE',
                      value: _formatDate(_travelDate),
                      onTap: _selectDate,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _buildPassengerOption()),
                ],
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3E8),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFFDFC2)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: Color(0xFFB85C00),
                        size: 19,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: Color(0xFF8D4900),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  onPressed: _isSearching ? null : _submitSearch,
                  style: FilledButton.styleFrom(
                    backgroundColor: _primary,
                    disabledBackgroundColor: _primary.withValues(alpha: 0.5),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 0,
                  ),
                  child: _isSearching
                      ? const SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                          ),
                        )
                      : const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.search_rounded, size: 22),
                            SizedBox(width: 9),
                            Text(
                              'Search available trips',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLocationSelector() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF9FBF9),
        border: Border.all(color: const Color(0xFFE5ECE7)),
        borderRadius: BorderRadius.circular(17),
      ),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 7, 54, 7),
            child: Column(
              children: [
                _buildLocationRow(
                  label: 'FROM',
                  value: _origin,
                  icon: Icons.trip_origin_rounded,
                  iconColor: _primary,
                  onTap: () => _selectLocation(isOrigin: true),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 11),
                  child: Row(
                    children: [
                      Container(
                        height: 22,
                        width: 1.5,
                        color: const Color(0xFFD1DDD5),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Divider(height: 1, color: Color(0xFFE5ECE7)),
                      ),
                    ],
                  ),
                ),
                _buildLocationRow(
                  label: 'TO',
                  value: _destination,
                  icon: Icons.location_on_rounded,
                  iconColor: const Color(0xFFE58B39),
                  onTap: () => _selectLocation(isOrigin: false),
                ),
              ],
            ),
          ),
          Positioned(
            right: 12,
            child: Material(
              color: const Color(0xFFE5F4EB),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFD4EBDD)),
              ),
              child: InkWell(
                onTap: _swapLocations,
                borderRadius: BorderRadius.circular(12),
                child: const SizedBox(
                  width: 40,
                  height: 44,
                  child: Icon(
                    Icons.swap_vert_rounded,
                    color: _primary,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocationRow({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 21),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 9,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w900,
                      color: _muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: _muted,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTravelOption({
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return Material(
      color: const Color(0xFFF8FAF8),
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: const Color(0xFFE6EDE8)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: _primary, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 9,
                        letterSpacing: 0.35,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _text,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Tap to change',
                style: TextStyle(color: _muted, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPassengerOption() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAF8),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE6EDE8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.people_alt_outlined, color: _primary, size: 16),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'PASSENGERS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _muted,
                    fontSize: 9,
                    letterSpacing: 0.35,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _passengerButton(
                icon: Icons.remove_rounded,
                enabled: _passengers > 1,
                onTap: () => _changePassengers(-1),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    '$_passengers',
                    style: const TextStyle(
                      color: _text,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              _passengerButton(
                icon: Icons.add_rounded,
                enabled: _passengers < 9,
                onTap: () => _changePassengers(1),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '1–9 passengers',
            style: TextStyle(color: _muted, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _passengerButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 27,
        height: 27,
        decoration: BoxDecoration(
          color: enabled ? const Color(0xFFE5F4EB) : const Color(0xFFEDEFEF),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          size: 17,
          color: enabled ? _primary : const Color(0xFFADB5B0),
        ),
      ),
    );
  }

  Widget _buildQuickFeatures() {
    final features = [
      const _FeatureData(
        icon: Icons.route_rounded,
        title: 'Easy routes',
        subtitle: 'Plan your trip',
      ),
      const _FeatureData(
        icon: Icons.confirmation_number_outlined,
        title: 'Digital tickets',
        subtitle: 'Travel paperless',
      ),
      const _FeatureData(
        icon: Icons.lock_outline_rounded,
        title: 'Secure booking',
        subtitle: 'Protected process',
      ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 25),
      child: Row(
        children: [
          for (var i = 0; i < features.length; i++) ...[
            Expanded(child: _buildFeatureItem(features[i])),
            if (i != features.length - 1) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildFeatureItem(_FeatureData feature) {
    return Column(
      children: [
        Container(
          width: 43,
          height: 43,
          decoration: BoxDecoration(
            color: const Color(0xFFE5F3E9),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(feature.icon, color: _primary, size: 21),
        ),
        const SizedBox(height: 8),
        Text(
          feature.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _text,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          feature.subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _muted, fontSize: 9),
        ),
      ],
    );
  }

  Widget _buildPopularRoutes() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Popular journeys',
                  style: TextStyle(
                    color: _text,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              Text(
                'EXPLORE',
                style: TextStyle(
                  color: _primary,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          const Text(
            'Choose a route to start planning faster.',
            style: TextStyle(color: _muted, fontSize: 12),
          ),
          const SizedBox(height: 14),
          for (final route in _popularRoutes) ...[
            _buildPopularRouteCard(route),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _buildPopularRouteCard(_PopularRoute route) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: () => _applyRoute(route.origin, route.destination),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE7EDE9)),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5ED),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(route.icon, color: _primary, size: 23),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${route.origin}  →  ${route.destination}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _text,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      route.subtitle,
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 15,
                color: _primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentSearches() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recent searches',
            style: TextStyle(
              color: _text,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          for (final request in _recentSearches)
            Container(
              margin: const EdgeInsets.only(bottom: 9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: const Color(0xFFE7EDE9)),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE8F5ED),
                  child: Icon(Icons.history_rounded, color: _primary),
                ),
                title: Text(
                  '${request.origin} → ${request.destination}',
                  style: const TextStyle(
                    color: _text,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                subtitle: Text(
                  '${_formatShortDate(request.travelDate)} • '
                  '${request.passengers} passenger'
                  '${request.passengers == 1 ? '' : 's'}',
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: _muted,
                ),
                onTap: () {
                  setState(() {
                    _origin = request.origin;
                    _destination = request.destination;
                    _travelDate = request.travelDate;
                    _passengers = request.passengers;
                    _errorMessage = null;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }
}

@immutable
class _PopularRoute {
  const _PopularRoute({
    required this.origin,
    required this.destination,
    required this.subtitle,
    required this.icon,
  });

  final String origin;
  final String destination;
  final String subtitle;
  final IconData icon;
}

@immutable
class _FeatureData {
  const _FeatureData({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;
}
