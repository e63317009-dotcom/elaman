/// SmartTrip Ethiopia — Production-oriented seat selection screen.
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../l10n/app_localizations.dart';
import '../main.dart' show AppLanguageController;
import 'booking_screen.dart';

class SeatSelectionScreen extends StatefulWidget {
  const SeatSelectionScreen({
    super.key,
    required this.tripId,
    required this.loadSeats,
    this.onContinue,
    this.onSubmitBooking,
    this.onProceedToPayment,
    this.onBookingComplete,
    this.tripTitle = 'Bus Trip',
    this.origin = 'Origin',
    this.destination = 'Destination',
    this.departureAt,
    this.currency = 'ETB',
    this.farePerSeat,
    this.serviceFee = 0,
    this.discountAmount = 0,
    this.maxSelectableSeats = 6,
  }) : assert(tripId != ''),
       assert(maxSelectableSeats > 0),
       assert(farePerSeat == null || farePerSeat >= 0),
       assert(serviceFee >= 0),
       assert(discountAmount >= 0);

  final String tripId;
  final Future<List<SeatInfo>> Function(String tripId) loadSeats;

  /// Optional custom continuation callback. When provided by TripBookingFlow,
  /// this handles pushing BookingScreen with full trip & label context.
  final Future<void> Function(List<String> seatIds)? onContinue;

  /// Optional backend submission callback if pushing BookingScreen directly.
  final BookingSubmitCallback? onSubmitBooking;

  /// Optional callback when user taps "Proceed to Payment" after booking.
  final PaymentProceedCallback? onProceedToPayment;

  /// Optional callback when BookingScreen returns a result.
  final void Function(BookingSubmissionResult? result)? onBookingComplete;

  final String tripTitle;
  final String origin;
  final String destination;
  final DateTime? departureAt;

  final String currency;
  final double? farePerSeat;
  final double serviceFee;
  final double discountAmount;
  final int maxSelectableSeats;

  @override
  State<SeatSelectionScreen> createState() => _SeatSelectionScreenState();
}

@immutable
class SeatInfo {
  const SeatInfo({
    required this.id,
    required this.label,
    required this.isAvailable,
    this.row,
    this.column,
    this.fare,
  });

  final String id;
  final String label;
  final bool isAvailable;
  final int? row;
  final int? column;
  final double? fare;
}

class _SeatSelectionScreenState extends State<SeatSelectionScreen> {
  static const Color _brandColor = Color(0xFF126B45);
  static const Color _availableColor = Color(0xFFE8F5ED);
  static const Color _selectedColor = Color(0xFF126B45);
  static const Color _unavailableColor = Color(0xFFE9EAEC);
  static const double _vipSurcharge = 50.0;

  List<SeatInfo> _seats = const <SeatInfo>[];
  final Set<String> _selectedSeatIds = <String>{};

  bool _isLoading = true;
  bool _isContinuing = false;

  bool _hasLoadError = false;
  int _requestVersion = 0;

  static String _tr(
    AppLocalizations? l10n, {
    required String en,
    required String am,
    required String om,
    required String ti,
  }) {
    final String code = (l10n?.localeName ?? 'en').toLowerCase();
    if (code.startsWith('am')) return am;
    if (code.startsWith('om')) return om;
    if (code.startsWith('ti')) return ti;
    return en;
  }

  AppLanguageController? _resolveLanguageController() {
    try {
      final Object? candidate =
          (AppServices.instance as dynamic).languageController;
      if (candidate is AppLanguageController) {
        return candidate;
      }
    } catch (_) {
      // Fallback when controller is not exposed on AppServices.instance.
    }
    return null;
  }

  void _selectLanguage(String code) {
    final AppLanguageController? controller = _resolveLanguageController();
    if (controller == null) return;

    final dynamic dyn = controller;
    try {
      dyn.setLanguage(code);
      return;
    } catch (_) {}

    try {
      dyn.setLocale(Locale(code));
    } catch (_) {}
  }

  Widget _buildAppBarLanguageAction(AppLocalizations? l10n) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.translate_rounded),
      tooltip: _tr(l10n, en: 'Language', am: 'ቋንቋ', om: 'Afaan', ti: 'ቋንቋ'),
      onSelected: _selectLanguage,
      itemBuilder: (BuildContext menuContext) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'en', child: Text('English')),
        PopupMenuItem<String>(value: 'am', child: Text('አማርኛ')),
        PopupMenuItem<String>(value: 'om', child: Text('Afaan Oromoo')),
        PopupMenuItem<String>(value: 'ti', child: Text('ትግርኛ')),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _loadInventory();
  }

  @override
  void didUpdateWidget(covariant SeatSelectionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.tripId != widget.tripId ||
        oldWidget.loadSeats != widget.loadSeats) {
      _selectedSeatIds.clear();
      _seats = const <SeatInfo>[];
      _requestVersion++;
      _loadInventory();
    }
  }

  void _validateInventory(List<SeatInfo> seats) {
    final ids = <String>{};

    for (final seat in seats) {
      final id = seat.id.trim();
      final label = seat.label.trim();

      if (id.isEmpty || label.isEmpty || !ids.add(id)) {
        throw const FormatException(
          'The seat inventory contains an invalid or duplicate seat.',
        );
      }

      final fare = seat.fare;
      if (fare != null && (!fare.isFinite || fare < 0)) {
        throw const FormatException(
          'The seat inventory contains an invalid fare.',
        );
      }
    }
  }

  Future<void> _loadInventory() async {
    if (!mounted) return;

    final requestVersion = ++_requestVersion;
    final requestedTripId = widget.tripId;
    final loadSeats = widget.loadSeats;

    setState(() {
      _isLoading = true;
      _hasLoadError = false;
    });

    try {
      final result = await loadSeats(requestedTripId);
      _validateInventory(result);

      if (!mounted || requestVersion != _requestVersion) return;

      setState(() {
        _seats = List<SeatInfo>.unmodifiable(result);

        _selectedSeatIds.removeWhere(
          (id) =>
              !_seats.any((seat) => seat.id.trim() == id && seat.isAvailable),
        );

        _isLoading = false;
        _hasLoadError = false;
      });
    } catch (_) {
      if (!mounted || requestVersion != _requestVersion) return;

      setState(() {
        _isLoading = false;
        _hasLoadError = true;
      });
    }
  }

  bool _isVipRow1Seat(SeatInfo seat) {
    if (seat.row != null) return seat.row == 1;
    final match = RegExp(r'^\s*(\d+)').firstMatch(seat.label);
    return match != null && match.group(1) == '1';
  }

  double _fareFor(SeatInfo seat) {
    final base = widget.farePerSeat;
    if (base != null && base > 0) {
      final surcharge = _isVipRow1Seat(seat) ? _vipSurcharge : 0.0;
      return base + surcharge;
    }

    final seatFare = seat.fare;
    if (seatFare != null && seatFare > 0) {
      return seatFare;
    }

    return (base ?? 0.0) + (_isVipRow1Seat(seat) ? _vipSurcharge : 0.0);
  }

  double get _totalFare {
    return _seats
        .where((seat) => _selectedSeatIds.contains(seat.id.trim()))
        .fold<double>(0, (total, seat) => total + _fareFor(seat));
  }

  bool get _hasValidSelection {
    return _selectedSeatIds.isNotEmpty &&
        _selectedSeatIds.length <= widget.maxSelectableSeats;
  }

  void _toggleSeat(SeatInfo seat) {
    final seatId = seat.id.trim();

    if (_isLoading || _isContinuing || !seat.isAvailable) return;

    setState(() {
      if (_selectedSeatIds.contains(seatId)) {
        _selectedSeatIds.remove(seatId);
        return;
      }

      if (_selectedSeatIds.length >= widget.maxSelectableSeats) {
        final AppLocalizations? l10n = AppLocalizations.of(context);
        final String limitMessage = _tr(
          l10n,
          en: 'You can select up to ${widget.maxSelectableSeats} seats.',
          am: 'እስከ ${widget.maxSelectableSeats} መቀመጫዎች መምረጥ ይችላሉ።',
          om: 'Teessoo hanga ${widget.maxSelectableSeats} filachuu dandeessu.',
          ti: 'ክሳብ ${widget.maxSelectableSeats} መናበሪ ክትመርጹ ትኽእሉ ኢኹም።',
        );

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(limitMessage)));
        return;
      }

      _selectedSeatIds.add(seatId);
    });
  }

  Future<void> _openBookingScreenDirect(List<SeatInfo> selectedSeats) async {
    final submitCallback = widget.onSubmitBooking;
    if (submitCallback == null) {
      throw StateError('Booking submission handler is not configured.');
    }

    final seatIds = selectedSeats.map((s) => s.id.trim()).toList();
    final seatLabels = selectedSeats
        .map((s) => s.label.trim().toUpperCase())
        .toList();
    final seatFares = selectedSeats.map(_fareFor).toList();
    final effectiveFarePerSeat = seatFares.isNotEmpty
        ? seatFares.first
        : (widget.farePerSeat ?? 0.0);

    final result = await Navigator.of(context).push<BookingSubmissionResult?>(
      MaterialPageRoute<BookingSubmissionResult?>(
        builder: (context) => BookingScreen(
          tripId: widget.tripId,
          tripTitle: widget.tripTitle,
          origin: widget.origin,
          destination: widget.destination,
          departureAt: widget.departureAt ?? DateTime.now(),
          selectedSeatIds: seatIds,
          selectedSeatLabels: seatLabels,
          selectedSeatFares: seatFares,
          farePerSeat: effectiveFarePerSeat,
          currency: widget.currency,
          serviceFee: widget.serviceFee,
          discountAmount: widget.discountAmount,
          onSubmitBooking: submitCallback,
          onProceedToPayment: widget.onProceedToPayment,
        ),
      ),
    );

    if (!mounted) return;
    widget.onBookingComplete?.call(result);
    await _loadInventory();
  }

  Future<void> _continueToBooking() async {
    if (!_hasValidSelection || _isContinuing || _isLoading) return;

    final selectedIds = List<String>.unmodifiable(_selectedSeatIds);
    final customContinue = widget.onContinue;
    final AppLocalizations? initialL10n = AppLocalizations.of(context);

    setState(() {
      _isContinuing = true;
    });

    try {
      _validateInventory(_seats);

      final cachedById = <String, SeatInfo>{
        for (final seat in _seats) seat.id.trim(): seat,
      };

      final selectedSeats = <SeatInfo>[];

      for (final id in selectedIds) {
        final seat = cachedById[id];

        if (seat == null || !seat.isAvailable) {
          throw StateError(
            _tr(
              initialL10n,
              en: 'Seat $id is no longer available. Please refresh and select again.',
              am: 'መቀመጫ $id ከአሁን በኋላ አይገኝም። እባክዎ ያድሱ እና እንደገና ይምረጡ።',
              om: 'Teessoon $id amma booda hin argamu. Maaloo haaromsaa irra deebi\'ii filadhaa.',
              ti: 'መናበሪ $id ድሕሪ ሕጂ ኣይርከብን። በጃኹም ኣሐድሱ እሞ ደጊምኩም ምረጹ።',
            ),
          );
        }

        selectedSeats.add(seat);
      }

      if (selectedSeats.isEmpty ||
          selectedSeats.length > widget.maxSelectableSeats) {
        throw StateError(
          _tr(
            initialL10n,
            en: 'Please select a valid number of seats.',
            am: 'እባክዎ ትክክለኛ የመቀመጫ ብዛት ይምረጡ።',
            om: 'Maaloo lakkoofsa teessoo sirrii filadhaa.',
            ti: 'በጃኹም ቅኑዕ ቁጽሪ መናበሪ ምረጹ።',
          ),
        );
      }

      final seatIds = List<String>.unmodifiable(
        selectedSeats.map((seat) => seat.id.trim()),
      );

      if (!mounted) return;

      if (customContinue != null) {
        await customContinue(seatIds);
      } else {
        await _openBookingScreenDirect(selectedSeats);
      }
    } catch (error) {
      if (!mounted) return;

      final AppLocalizations? currentL10n = AppLocalizations.of(context);
      final message = error is StateError
          ? error.message.toString()
          : _tr(
              currentL10n,
              en: 'Could not continue. Please refresh the seats and try again.',
              am: 'መቀጠል አልተቻለም። እባክዎ መቀመጫዎችን አድሰው እንደገና ይሞክሩ።',
              om: 'Itti fufuun hin danda\'amne. Maaloo teessoowwan haaromsaa irra deebi\'ii yaalaa.',
              ti: 'ምቕጻል ኣይተኻእለን። በጃኹም መናበሪታት ኣሐዲስኩም ደጊምኩም ፈትኑ።',
            );

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) {
        setState(() {
          _isContinuing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _tr(
            l10n,
            en: 'Select Your Seats',
            am: 'መቀመጫዎችዎን ይምረጡ',
            om: 'Teessoowwan Keessan Filadhaa',
            ti: 'መናበሪታትኩም ምረጹ',
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: _tr(
              l10n,
              en: 'Refresh seat availability',
              am: 'የመቀመጫ ክፍትነት ያድሱ',
              om: 'Argamuu teessoo haaromsaa',
              ti: 'ክፍትነት መናበሪ ኣሐድስ',
            ),
            onPressed: _isLoading || _isContinuing ? null : _loadInventory,
            icon: const Icon(Icons.refresh),
          ),
          _buildAppBarLanguageAction(l10n),
        ],
      ),
      body: SafeArea(child: _buildBody(context, theme, l10n)),
      bottomNavigationBar: _isLoading || _hasLoadError
          ? null
          : _buildBottomBar(theme, l10n),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ThemeData theme,
    AppLocalizations? l10n,
  ) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              _tr(
                l10n,
                en: 'Loading available seats...',
                am: 'ክፍት መቀመጫዎችን በመጫን ላይ...',
                om: 'Teessoowwan banaa fe\'aa jira...',
                ti: 'ክፉት መናበሪታት ይጽዓን ኣሎ...',
              ),
            ),
          ],
        ),
      );
    }

    if (_hasLoadError) {
      final String errorText = _tr(
        l10n,
        en: 'Unable to load seats. Check your connection and try again.',
        am: 'መቀመጫዎችን መጫን አልተቻለም። ግንኙነትዎን አረጋግጠው እንደገና ይሞክሩ።',
        om: 'Teessoowwan fe\'uun hin danda\'amne. Walqunnamtii keessan mirkaneessaa irra deebi\'ii yaalaa.',
        ti: 'መናበሪታት ምጽዓን ኣይተኻእለን። ርክብኩም ኣረጋጊጽኩም ደጊምኩም ፈትኑ።',
      );

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.event_seat_outlined,
                size: 56,
                color: Colors.grey,
              ),
              const SizedBox(height: 16),
              Text(
                errorText,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _isLoading ? null : _loadInventory,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(
                  _tr(
                    l10n,
                    en: 'Retry',
                    am: 'እንደገና ይሞክሩ',
                    om: 'Irra deebi\'ii yaalaa',
                    ti: 'ደጊምኩም ፈትኑ',
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _brandColor,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_seats.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.event_seat_outlined,
                size: 56,
                color: Colors.grey,
              ),
              const SizedBox(height: 12),
              Text(
                _tr(
                  l10n,
                  en: 'No seat inventory is available for this trip.',
                  am: 'ለዚህ ጉዞ ምንም የመቀመጫ ዝርዝር አልተገኘም።',
                  om: 'Galmeen teessoo imalli kanaaf hin argamne.',
                  ti: 'ንዚ ጉዕዞ ዝኸውን ዝርዝር መናበሪ ኣይተረኽበን።',
                ),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loadInventory,
                icon: const Icon(Icons.refresh),
                label: Text(
                  _tr(
                    l10n,
                    en: 'Refresh',
                    am: 'ያድሱ',
                    om: 'Haaromsaa',
                    ti: 'ኣሐድስ',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final availableCount = _seats.where((seat) => seat.isAvailable).length;

    return RefreshIndicator(
      onRefresh: _loadInventory,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          _buildTripSummary(theme, availableCount, l10n),
          const SizedBox(height: 24),
          _buildLegend(l10n),
          const SizedBox(height: 24),
          _buildSeatLayout(theme, l10n),
          const SizedBox(height: 20),
          Text(
            _tr(
              l10n,
              en: 'Select up to ${widget.maxSelectableSeats} seats.',
              am: 'እስከ ${widget.maxSelectableSeats} መቀመጫዎች ይምረጡ።',
              om: 'Teessoo hanga ${widget.maxSelectableSeats} filadhaa.',
              ti: 'ክሳብ ${widget.maxSelectableSeats} መናበሪታት ምረጹ።',
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildTripSummary(
    ThemeData theme,
    int availableCount,
    AppLocalizations? l10n,
  ) {
    final selectedSeats = _seats
        .where((seat) => _selectedSeatIds.contains(seat.id.trim()))
        .toList();

    final hasSelection = selectedSeats.isNotEmpty;
    final activePerSeatFare = hasSelection
        ? (selectedSeats.every(
                (s) =>
                    (_fareFor(s) - _fareFor(selectedSeats.first)).abs() < 0.01,
              )
              ? _fareFor(selectedSeats.first)
              : null)
        : widget.farePerSeat;

    final String vipBonus = _vipSurcharge.toStringAsFixed(2);
    final String fareLine = activePerSeatFare != null
        ? (hasSelection && _isVipRow1Seat(selectedSeats.first)
              ? _tr(
                  l10n,
                  en: 'Fare: ${_formatMoney(activePerSeatFare)} per seat (VIP +$vipBonus)',
                  am: 'ክፍያ፡ በአንድ መቀመጫ ${_formatMoney(activePerSeatFare)} (VIP +$vipBonus)',
                  om: 'Kaffaltii: Teessoo tokkoof ${_formatMoney(activePerSeatFare)} (VIP +$vipBonus)',
                  ti: 'ክፍሊት፡ ንሓደ መናበሪ ${_formatMoney(activePerSeatFare)} (VIP +$vipBonus)',
                )
              : _tr(
                  l10n,
                  en: 'Fare: ${_formatMoney(activePerSeatFare)} per seat',
                  am: 'ክፍያ፡ በአንድ መቀመጫ ${_formatMoney(activePerSeatFare)}',
                  om: 'Kaffaltii: Teessoo tokkoof ${_formatMoney(activePerSeatFare)}',
                  ti: 'ክፍሊት፡ ንሓደ መናበሪ ${_formatMoney(activePerSeatFare)}',
                ))
        : _tr(
            l10n,
            en: 'Fare: Varies by selected seat',
            am: 'ክፍያ፡ እንደተመረጠው መቀመጫ ይለያያል',
            om: 'Kaffaltii: Teessoo filatameen adda ta\'a',
            ti: 'ክፍሊት፡ ብዝተመርጸ መናበሪ ይፈላለ',
          );

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _tr(
                l10n,
                en: 'Trip seat availability',
                am: 'የጉዞ መቀመጫ ክፍትነት',
                om: 'Argamuu teessoo imalaa',
                ti: 'ክፍትነት መናበሪ ጉዕዞ',
              ),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.event_seat_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _tr(
                      l10n,
                      en: '$availableCount seats available',
                      am: '$availableCount መቀመጫዎች ክፍት ናቸው',
                      om: 'Teessoo $availableCount banaadha',
                      ti: '$availableCount መናበሪ ክፉት ኣሎ',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.check_circle_outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _tr(
                      l10n,
                      en: '${_selectedSeatIds.length} seats selected',
                      am: '${_selectedSeatIds.length} መቀመጫዎች ተመርጠዋል',
                      om: 'Teessoo ${_selectedSeatIds.length} filatameera',
                      ti: '${_selectedSeatIds.length} መናበሪ ተመሪጹ',
                    ),
                  ),
                ),
              ],
            ),
            if (widget.farePerSeat != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.payments_outlined),
                  const SizedBox(width: 8),
                  Expanded(child: Text(fareLine)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLegend(AppLocalizations? l10n) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: [
        _legendItem(
          color: _availableColor,
          borderColor: _brandColor,
          label: _tr(l10n, en: 'Available', am: 'ክፍት', om: 'Banaa', ti: 'ክፉት'),
          textColor: _brandColor,
        ),
        _legendItem(
          color: _selectedColor,
          borderColor: _selectedColor,
          label: _tr(
            l10n,
            en: 'Selected',
            am: 'የተመረጠ',
            om: 'Filatame',
            ti: 'ዝተመርጸ',
          ),
          textColor: _selectedColor,
        ),
        _legendItem(
          color: _unavailableColor,
          borderColor: Colors.grey.shade400,
          label: _tr(
            l10n,
            en: 'Unavailable',
            am: 'የማይገኝ',
            om: 'Hin argamu',
            ti: 'ኣይርከብን',
          ),
          textColor: Colors.grey.shade700,
        ),
      ],
    );
  }

  Widget _legendItem({
    required Color color,
    required Color borderColor,
    required String label,
    required Color textColor,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: borderColor),
            borderRadius: BorderRadius.circular(5),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: textColor)),
      ],
    );
  }

  Widget _buildSeatLayout(ThemeData theme, AppLocalizations? l10n) {
    final rows = _groupSeatsByRow();

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.directions_bus_outlined),
                  const SizedBox(width: 8),
                  Text(
                    _tr(
                      l10n,
                      en: 'FRONT OF BUS',
                      am: 'የአውቶቡሱ ፊት ለፊት',
                      om: 'FUULDURA BAASII',
                      ti: 'ቅድመ ገጽ ኣውቶቡስ',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            for (final row in rows) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < row.length; i++) ...[
                    if (i > 0 && _isAisle(row, i)) const SizedBox(width: 28),
                    if (i > 0 && !_isAisle(row, i)) const SizedBox(width: 10),
                    _buildSeat(row[i], l10n),
                  ],
                ],
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }

  List<List<SeatInfo>> _groupSeatsByRow() {
    final sorted = List<SeatInfo>.of(_seats);

    sorted.sort((a, b) {
      final rowA = a.row ?? _rowFromLabel(a.label);
      final rowB = b.row ?? _rowFromLabel(b.label);

      final rowComparison = rowA.compareTo(rowB);
      if (rowComparison != 0) return rowComparison;

      final columnA = a.column ?? _columnFromLabel(a.label);
      final columnB = b.column ?? _columnFromLabel(b.label);

      return columnA.compareTo(columnB);
    });

    final groups = <int, List<SeatInfo>>{};

    for (final seat in sorted) {
      final rowNumber = seat.row ?? _rowFromLabel(seat.label);
      groups.putIfAbsent(rowNumber, () => <SeatInfo>[]).add(seat);
    }

    final sortedKeys = groups.keys.toList()..sort();
    return [for (final key in sortedKeys) groups[key]!];
  }

  int _rowFromLabel(String label) {
    final match = RegExp(r'\d+').firstMatch(label.trim());
    return match == null ? 9999 : int.parse(match.group(0)!);
  }

  int _columnFromLabel(String label) {
    final match = RegExp(r'[A-Za-z]+').firstMatch(label.trim());
    if (match == null) return 9999;

    var result = 0;

    for (final code in match.group(0)!.toUpperCase().codeUnits) {
      result = result * 26 + code - 64;
    }

    return result;
  }

  bool _isAisle(List<SeatInfo> row, int index) {
    return index == 2 && row.length >= 4;
  }

  Widget _buildSeat(SeatInfo seat, AppLocalizations? l10n) {
    final selected = _selectedSeatIds.contains(seat.id.trim());
    final available = seat.isAvailable;

    final background = selected
        ? _selectedColor
        : available
        ? _availableColor
        : _unavailableColor;

    final foreground = selected
        ? Colors.white
        : available
        ? _brandColor
        : Colors.grey.shade600;

    final border = selected
        ? _selectedColor
        : available
        ? _brandColor
        : Colors.grey.shade400;

    final String stateLabel = selected
        ? _tr(l10n, en: 'selected', am: 'የተመረጠ', om: 'filatame', ti: 'ዝተመርጸ')
        : available
        ? _tr(l10n, en: 'available', am: 'ክፍት', om: 'banaa', ti: 'ክፉት')
        : _tr(
            l10n,
            en: 'unavailable',
            am: 'የማይገኝ',
            om: 'hin argamu',
            ti: 'ኣይርከብን',
          );

    final String seatNoun = _tr(
      l10n,
      en: 'Seat',
      am: 'መቀመጫ',
      om: 'Teessoo',
      ti: 'መናበሪ',
    );

    final String tooltipText = available
        ? '$seatNoun ${seat.label}'
        : _tr(
            l10n,
            en: 'Seat ${seat.label} is unavailable',
            am: 'መቀመጫ ${seat.label} አይገኝም',
            om: 'Teessoon ${seat.label} hin argamu',
            ti: 'መናበሪ ${seat.label} ኣይርከብን',
          );

    return Semantics(
      button: available,
      selected: selected,
      enabled: available && !_isContinuing,
      label: '$seatNoun ${seat.label}, $stateLabel',
      child: Tooltip(
        message: tooltipText,
        child: InkWell(
          onTap: available ? () => _toggleSeat(seat) : null,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 54,
            height: 56,
            decoration: BoxDecoration(
              color: background,
              border: Border.all(color: border, width: 1.4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected
                      ? Icons.check_circle
                      : available
                      ? Icons.event_seat_outlined
                      : Icons.block,
                  size: 19,
                  color: foreground,
                ),
                const SizedBox(height: 3),
                Text(
                  seat.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(ThemeData theme, AppLocalizations? l10n) {
    final canContinue = _hasValidSelection && !_isContinuing;

    return Material(
      elevation: 8,
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _tr(
                            l10n,
                            en: '${_selectedSeatIds.length} seat(s) selected',
                            am: '${_selectedSeatIds.length} መቀመጫ(ዎች) ተመርጠዋል',
                            om: 'Teessoo ${_selectedSeatIds.length} filatameera',
                            ti: '${_selectedSeatIds.length} መናበሪ(ታት) ተመሪጹ',
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _formatMoney(_totalFare),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: _brandColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: canContinue ? _continueToBooking : null,
                    icon: _isContinuing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.arrow_forward),
                    label: Text(
                      _isContinuing
                          ? _tr(
                              l10n,
                              en: 'Continuing...',
                              am: 'በመቀጠል ላይ...',
                              om: 'Itti fufaa jira...',
                              ti: 'ኣብ ምቕጻል...',
                            )
                          : _tr(
                              l10n,
                              en: 'Continue',
                              am: 'ይቀጥሉ',
                              om: 'Itti fufaa',
                              ti: 'ቀጽሉ',
                            ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _brandColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatMoney(double amount) {
    final String curr = widget.currency.trim().isEmpty
        ? 'ETB'
        : widget.currency.trim();
    return '$curr ${amount.toStringAsFixed(2)}';
  }
}
