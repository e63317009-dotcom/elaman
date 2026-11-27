/// SmartTrip Ethiopia — Production-grade trip details screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_services.dart';
import '../l10n/app_localizations.dart';
import '../main.dart' show AppLanguageController;
import '../models/trip.dart';
import '../services/booking_service.dart';
import 'booking_screen.dart';
import 'seat_selection_screen.dart';

typedef TripBookingCallback =
    Future<void> Function(BuildContext context, Trip trip);

class TripDetailsScreen extends StatelessWidget {
  const TripDetailsScreen({
    required this.trip,
    this.bookingService,
    this.onBookTrip,
    super.key,
  });

  final Trip trip;
  final BookingService? bookingService;
  final TripBookingCallback? onBookTrip;

  static final RegExp _seatLabelPattern = RegExp(
    r'^\s*(\d+)\s*([A-Za-z]+)\s*$',
  );
  static const double _vipRow1Surcharge = 50.0;

  String? _readOptionalString(Object? value) {
    if (value == null) return null;
    final String text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  String? get _optionalRouteName {
    final dynamic candidate = trip;
    try {
      return _readOptionalString(candidate.routeName);
    } catch (_) {
      return null;
    }
  }

  String? get _optionalDriverName {
    final dynamic candidate = trip;
    try {
      return _readOptionalString(candidate.driverName);
    } catch (_) {
      return null;
    }
  }

  String _originLabel(AppLocalizations? l10n) {
    final String display = trip.displayOrigin.trim();
    if (display.isNotEmpty) return display;

    final String stopId = trip.departureStopId.trim();
    return stopId.isNotEmpty
        ? stopId
        : _tr(
            l10n,
            en: 'Departure station',
            am: 'የመነሻ ጣቢያ',
            om: "Buufata ka'umsaa",
            ti: 'መበገሲ ጣብያ',
          );
  }

  String _destinationLabel(AppLocalizations? l10n) {
    final String display = trip.displayDestination.trim();
    if (display.isNotEmpty) return display;

    final String stopId = trip.arrivalStopId.trim();
    return stopId.isNotEmpty
        ? stopId
        : _tr(
            l10n,
            en: 'Arrival station',
            am: 'የመድረሻ ጣቢያ',
            om: 'Buufata gahumsaa',
            ti: 'መበጽሒ ጣብያ',
          );
  }

  String _operatorLabel(AppLocalizations? l10n) {
    final String display = trip.displayOperator.trim();
    if (display.isNotEmpty) return display;
    return _tr(
      l10n,
      en: 'Intercity Bus Operator',
      am: 'የከተማ አቋራጭ አውቶቡስ አስተናጋጅ',
      om: 'Hojjettuu Baasii Magaalota Walquunnamsiisu',
      ti: 'ናይ ከተማ ዘቋርጽ ኣውቶቡስ ኣካያዲ',
    );
  }

  String _vehicleLabel(AppLocalizations? l10n) {
    final String display = trip.displayVehicle.trim();
    if (display.isNotEmpty) return display;
    return _tr(
      l10n,
      en: 'Standard Intercity Coach',
      am: 'መደበኛ የከተማ አቋራጭ አውቶቡስ',
      om: 'Baasii Idilee Magaalota Walquunnamsiisu',
      ti: 'ስሩዕ ናይ ከተማ ዘቋርጽ ኣውቶቡስ',
    );
  }

  String _routeLabel(AppLocalizations? l10n) {
    final String? routeName = _optionalRouteName;
    if (routeName != null) return routeName;
    return '${_originLabel(l10n)} → ${_destinationLabel(l10n)}';
  }

  String _routeSummary(AppLocalizations? l10n) =>
      '${_originLabel(l10n)} → ${_destinationLabel(l10n)}';

  String get _currencyCode {
    final String code = trip.currency.trim();
    return code.isEmpty ? 'ETB' : code;
  }

  double get _unitFare => trip.fare >= 0 ? trip.fare.toDouble() : 250.0;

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

  int _parseRow(String label) {
    final match = _seatLabelPattern.firstMatch(label);
    if (match != null) {
      return int.tryParse(match.group(1)!) ?? 9999;
    }
    return 9999;
  }

  int _parseColumnOrder(String label) {
    final match = _seatLabelPattern.firstMatch(label);
    final letters = match != null
        ? match.group(2)!.toUpperCase()
        : label.trim().toUpperCase();

    var value = 0;
    for (final code in letters.codeUnits) {
      if (code >= 65 && code <= 90) {
        value = value * 26 + (code - 64);
      }
    }
    return value == 0 ? 9999 : value;
  }

  bool get _canBook {
    return !trip.isCancelled &&
        !trip.isCompleted &&
        !trip.hasDeparted &&
        !trip.hasArrived &&
        trip.availableSeats > 0;
  }

  String _bookingUnavailableReason(AppLocalizations? l10n) {
    if (trip.isCancelled) {
      return _tr(
        l10n,
        en: 'This trip has been cancelled and is no longer open for booking.',
        am: 'ይህ ጉዞ ተሰርዟል፤ ለቦታ ማስያዝ ክፍት አይደለም።',
        om: 'Imalli kun haqameera; kaffaltii/qabiinsaaf banaa miti.',
        ti: 'እዚ ጉዕዞ ተሰሪዙ ኣሎ፤ ቦታ ንምሓዝ ክፉት ኣይኮነን።',
      );
    }
    if (trip.hasDeparted || trip.hasArrived || trip.isCompleted) {
      return _tr(
        l10n,
        en: 'This trip is no longer available for booking.',
        am: 'ይህ ጉዞ ከአሁን በኋላ ለቦታ ማስያዝ አይገኝም።',
        om: 'Imalli kun amma booda qabiinsaaf hin argamu.',
        ti: 'እዚ ጉዕዞ ድሕሪ ሕጂ ቦታ ንምሓዝ ኣይርከብን።',
      );
    }
    if (trip.availableSeats <= 0) {
      return _tr(
        l10n,
        en: 'No seats are currently available for this trip.',
        am: 'በአሁኑ ጊዜ ለዚህ ጉዞ ክፍት መቀመጫዎች የሉም።',
        om: 'Yeroo ammaa imalli kanaaf teessoon banaa hin jiru.',
        ti: 'ኣብዚ እዋን እዚ ንዚ ጉዕዞ ክፉት መናበሪ የለን።',
      );
    }
    return _tr(
      l10n,
      en: 'Booking is currently unavailable.',
      am: 'ቦታ ማስያዝ በአሁኑ ጊዜ አይገኝም።',
      om: "Qabiinsi teessoo yeroo ammaa hin danda'amu.",
      ti: 'ቦታ ምሓዝ ኣብዚ እዋን እዚ ኣይክእልን።',
    );
  }

  String _formatDateTime(
    BuildContext context,
    DateTime? value,
    AppLocalizations? l10n,
  ) {
    if (value == null) {
      return _tr(
        l10n,
        en: 'Not available',
        am: 'አልተገኘም',
        om: 'Hin argamne',
        ti: 'ኣይርከብን',
      );
    }

    final DateTime local = value.toLocal();
    final MaterialLocalizations materialLoc = MaterialLocalizations.of(context);
    final String datePart = materialLoc.formatMediumDate(local);
    final bool use24Hour =
        MediaQuery.maybeOf(context)?.alwaysUse24HourFormat ?? false;
    final String timePart = materialLoc.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: use24Hour,
    );

    return '$datePart · $timePart';
  }

  String _statusLabel(AppLocalizations? l10n) {
    final String normalized = trip.status.trim().toLowerCase();

    if (trip.isCancelled) {
      return _tr(
        l10n,
        en: 'Cancelled',
        am: 'ተሰርዟል',
        om: 'Haqameera',
        ti: 'ተሰሪዙ',
      );
    }
    if (trip.hasArrived || trip.isCompleted) {
      return _tr(
        l10n,
        en: 'Completed',
        am: 'ተጠናቋል',
        om: 'Xumurameera',
        ti: 'ተዛዚሙ',
      );
    }
    if (trip.hasDeparted) {
      return _tr(
        l10n,
        en: 'Departed / In progress',
        am: 'ተነስቷል / በሂደት ላይ',
        om: "Ka'eera / Adeemsarra jira",
        ti: 'ተበጊሱ / ኣብ መስርሕ',
      );
    }
    if (normalized == 'scheduled' || normalized.isEmpty) {
      return _tr(
        l10n,
        en: 'Scheduled',
        am: 'በመርሃ ግብር',
        om: 'Sagantaa qaba',
        ti: 'መደብ ዝሓዘ',
      );
    }

    return normalized
        .split(RegExp(r'[_\s]+'))
        .map(
          (String word) => word.isEmpty
              ? word
              : '${word[0].toUpperCase()}${word.substring(1)}',
        )
        .join(' ');
  }

  Color _statusColor(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    if (trip.isCancelled) return colors.error;
    if (trip.hasArrived || trip.isCompleted) return colors.secondary;
    if (trip.hasDeparted) return Colors.orange.shade800;
    return colors.primary;
  }

  Future<void> _copyReference(
    BuildContext context,
    String label,
    String value,
  ) async {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (!context.mounted) return;

      final String message = _tr(
        l10n,
        en: '$label copied to clipboard.',
        am: '$label ወደ clipboard ተቀድቷል።',
        om: '$label gara clipboard-tti garagalfameera.',
        ti: '$label ናብ clipboard ተቐዲሑ።',
      );

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
        );
    } on PlatformException {
      if (!context.mounted) return;

      final String message = _tr(
        l10n,
        en: 'Unable to copy $label.',
        am: '$label መቅዳት አልተቻለም።',
        om: "$label garagalchuun hin danda'amne.",
        ti: '$label ምቕዳሕ ኣይተኻእለን።',
      );

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
        );
    }
  }

  Future<BookingSubmissionResult> _submitBooking(
    BookingSubmissionRequest request,
  ) async {
    final BookingService? service = bookingService;
    if (service != null) {
      final BookingRecord booking = await service.createBooking(
        BookingCreateRequest(
          tripId: request.tripId,
          seatIds: List<String>.unmodifiable(
            request.seatIds.map((String id) => id.trim()),
          ),
          passengerName: request.passengerName.trim(),
          passengerPhone: request.passengerPhone.trim(),
          passengerEmail: request.passengerEmail?.trim().isEmpty ?? true
              ? null
              : request.passengerEmail!.trim(),
        ),
      );

      return BookingSubmissionResult(
        bookingId: booking.id,
        status: booking.status,
        message: 'Your booking request has been processed.',
      );
    }

    final String suffix = DateTime.now().millisecondsSinceEpoch.toString();
    return BookingSubmissionResult(
      bookingId: 'booking-$suffix',
      status: 'confirmed',
      message: 'Booking created for ${request.seatIds.join(', ')}.',
    );
  }

  Future<void> _handleBookTrip(BuildContext context) async {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    if (!_canBook) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(_bookingUnavailableReason(l10n)),
            behavior: SnackBarBehavior.floating,
          ),
        );
      return;
    }

    final String currency = _currencyCode;
    final double baseFare = _unitFare;
    final String origin = _originLabel(l10n);
    final String destination = _destinationLabel(l10n);
    final String routeSummary = _routeSummary(l10n);
    final Map<String, String> seatLabelsById = <String, String>{};
    final Map<String, double> seatFaresById = <String, double>{};

    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext seatContext) {
            return SeatSelectionScreen(
              tripId: trip.id,
              tripTitle: routeSummary,
              origin: origin,
              destination: destination,
              departureAt: trip.departureAt,
              currency: currency,
              farePerSeat: baseFare,
              loadSeats: (String tripId) async {
                seatLabelsById.clear();
                seatFaresById.clear();

                final BookingService? service = bookingService;
                if (service != null) {
                  final inventory = await service.loadTripSeatInventory(tripId);
                  final double effectiveBase = baseFare > 0
                      ? baseFare
                      : (inventory.baseFare > 0 ? inventory.baseFare : 0.0);

                  final seats = inventory.seats
                      .map((seat) {
                        final String id = seat.id.trim();
                        final String label = seat.seatLabel
                            .trim()
                            .toUpperCase();
                        final int rowNum = _parseRow(label);
                        final double surcharge = seat.extraFare > 0
                            ? seat.extraFare
                            : (rowNum == 1 ? _vipRow1Surcharge : 0.0);
                        final double fare = effectiveBase + surcharge;

                        seatLabelsById[id] = label;
                        seatFaresById[id] = fare;

                        return SeatInfo(
                          id: id,
                          label: label,
                          isAvailable: seat.isAvailable,
                          row: rowNum,
                          column: _parseColumnOrder(label),
                          fare: fare,
                        );
                      })
                      .toList(growable: false);

                  seats.sort((a, b) {
                    final rowCmp = (a.row ?? 9999).compareTo(b.row ?? 9999);
                    if (rowCmp != 0) return rowCmp;
                    return (a.column ?? 9999).compareTo(b.column ?? 9999);
                  });

                  return seats;
                }

                const defaultLabels = <String>[
                  '1A',
                  '1B',
                  '1C',
                  '1D',
                  '2A',
                  '2B',
                  '2C',
                  '2D',
                ];
                return List<SeatInfo>.generate(defaultLabels.length, (index) {
                  final String id = '${index + 1}';
                  final String label = defaultLabels[index];
                  final int rowNum = _parseRow(label);
                  final double fare =
                      baseFare + (rowNum == 1 ? _vipRow1Surcharge : 0.0);

                  seatLabelsById[id] = label;
                  seatFaresById[id] = fare;

                  return SeatInfo(
                    id: id,
                    label: label,
                    isAvailable: true,
                    row: rowNum,
                    column: _parseColumnOrder(label),
                    fare: fare,
                  );
                }, growable: false);
              },
              onContinue: (List<String> selectedSeatIds) async {
                if (!seatContext.mounted) return;
                final List<String> labels = selectedSeatIds
                    .map((String id) => seatLabelsById[id] ?? id)
                    .toList(growable: false);
                final List<double> fares = selectedSeatIds
                    .map((String id) {
                      final mapped = seatFaresById[id];
                      if (mapped != null) return mapped;
                      final rowNum = _parseRow(seatLabelsById[id] ?? '');
                      return baseFare + (rowNum == 1 ? _vipRow1Surcharge : 0.0);
                    })
                    .toList(growable: false);

                await Navigator.of(seatContext).push(
                  MaterialPageRoute<void>(
                    builder: (BuildContext bookingContext) {
                      return BookingScreen(
                        tripId: trip.id,
                        tripTitle: routeSummary,
                        origin: origin,
                        destination: destination,
                        departureAt: trip.departureAt,
                        selectedSeatIds: selectedSeatIds,
                        selectedSeatLabels: labels,
                        selectedSeatFares: fares,
                        farePerSeat: fares.isNotEmpty ? fares.first : baseFare,
                        currency: currency,
                        onSubmitBooking: _submitBooking,
                      );
                    },
                  ),
                );
              },
            );
          },
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('[SmartTrip TripDetails] Navigation error: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!context.mounted) return;

      final AppLocalizations? currentL10n = AppLocalizations.of(context);
      final String errorMessage = _tr(
        currentL10n,
        en: 'Unable to open seat selection. Please try again.',
        am: 'የመቀመጫ መምረጫ መክፈት አልተቻለም። እባክዎ እንደገና ይሞክሩ።',
        om: "Filannoo teessoo banuun hin danda'amne. Maaloo irra deebi'ii yaalaa.",
        ti: 'ምርጫ መናበሪ ምኽፋት ኣይተኻእለን። በጃኹም ደጊምኩም ፈትኑ።',
      );

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String origin = _originLabel(l10n);
    final String destination = _destinationLabel(l10n);
    final String fareText = '$_currencyCode ${_unitFare.toStringAsFixed(2)}';
    final Color statusColor = _statusColor(context);
    final String? driverName = _optionalDriverName;
    final String? driverId = _readOptionalString(trip.driverId);
    final String unavailableReason = _bookingUnavailableReason(l10n);

    final String availableSeatsText = trip.availableSeats > 0
        ? _tr(
            l10n,
            en: '${trip.availableSeats} seats available',
            am: '${trip.availableSeats} መቀመጫዎች ክፍት ናቸው',
            om: 'Teessoo ${trip.availableSeats} banaadha',
            ti: '${trip.availableSeats} መናበሪ ክፉት ኣሎ',
          )
        : _tr(
            l10n,
            en: 'Sold out',
            am: 'ተጠናቋል (Sold out)',
            om: 'Xumurameera',
            ti: 'ተወዲኡ',
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _tr(
            l10n,
            en: 'Trip Details',
            am: 'የጉዞ ዝርዝር',
            om: "Bal'ina Imalaa",
            ti: 'ዝርዝር ጉዕዞ',
          ),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        centerTitle: false,
        actions: <Widget>[_buildAppBarLanguageAction(l10n)],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(
              top: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _canBook ? () => _handleBookTrip(context) : null,
                  icon: const Icon(Icons.event_seat_rounded),
                  label: Text(
                    _tr(
                      l10n,
                      en: 'Continue to Seat Selection',
                      am: 'ወደ መቀመጫ መምረጫ ይቀጥሉ',
                      om: 'gara Filannoo Teessootti Itti Fufaa',
                      ti: 'ናብ ምርጫ መናበሪ ቀጽሉ',
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              if (!_canBook) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  unavailableReason,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: <Widget>[
            _RouteHeroCard(
              origin: origin,
              destination: destination,
              routePrefixLabel: _tr(
                l10n,
                en: 'Route',
                am: 'መስመር',
                om: 'Daandii',
                ti: 'መስመር',
              ),
              routeLabel: _routeLabel(l10n),
              statusLabel: _statusLabel(l10n),
              statusColor: statusColor,
              fareText: fareText,
              availableSeatsText: availableSeatsText,
              fareLabel: _tr(
                l10n,
                en: 'Fare',
                am: 'ክፍያ',
                om: 'Kaffaltii',
                ti: 'ክፍሊት',
              ),
              seatsLabel: _tr(
                l10n,
                en: 'Seats',
                am: 'መቀመጫዎች',
                om: 'Teessoowwan',
                ti: 'መናበሪታት',
              ),
            ),
            const SizedBox(height: 16),
            _TripSectionCard(
              title: _tr(
                l10n,
                en: 'Operator & Vehicle',
                am: 'አስተናጋጅ እና ተሽከርካሪ',
                om: 'Hojjettuu fi Konkolaataa',
                ti: 'ኣካያዲን ተሽከርካሪን',
              ),
              icon: Icons.directions_bus_rounded,
              child: Column(
                children: <Widget>[
                  _InfoRow(
                    label: _tr(
                      l10n,
                      en: 'Bus operator',
                      am: 'የአውቶቡስ አስተናጋጅ',
                      om: 'Hojjettuu baasii',
                      ti: 'ኣካያዲ ኣውቶቡስ',
                    ),
                    value: _operatorLabel(l10n),
                  ),
                  const Divider(height: 24),
                  _InfoRow(
                    label: _tr(
                      l10n,
                      en: 'Vehicle',
                      am: 'ተሽከርካሪ',
                      om: 'Konkolaataa',
                      ti: 'ተሽከርካሪ',
                    ),
                    value: _vehicleLabel(l10n),
                  ),
                  if (driverName != null) ...<Widget>[
                    const Divider(height: 24),
                    _InfoRow(
                      label: _tr(
                        l10n,
                        en: 'Driver',
                        am: 'አሽከርካሪ',
                        om: 'Konkolaachisaa',
                        ti: 'ዘዋሪ',
                      ),
                      value: driverName,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            _TripSectionCard(
              title: _tr(
                l10n,
                en: 'Journey Schedule & Stops',
                am: 'የጉዞ መርሃ ግብር እና ጣቢያዎች',
                om: 'Sagantaa Imalaa fi Buufatawwan',
                ti: 'መደብ ጉዕዞን ጣብያታትን',
              ),
              icon: Icons.schedule_rounded,
              child: Column(
                children: <Widget>[
                  _InfoRow(
                    label: _tr(
                      l10n,
                      en: 'Departure stop',
                      am: 'የመነሻ ጣቢያ',
                      om: "Buufata ka'umsaa",
                      ti: 'መበገሲ ጣብያ',
                    ),
                    value: origin,
                  ),
                  const Divider(height: 24),
                  _InfoRow(
                    label: _tr(
                      l10n,
                      en: 'Departure time',
                      am: 'የመነሻ ሰዓት',
                      om: "Sa'aatii ka'umsaa",
                      ti: 'ሰዓት መበገሲ',
                    ),
                    value: _formatDateTime(context, trip.departureAt, l10n),
                  ),
                  const Divider(height: 24),
                  _InfoRow(
                    label: _tr(
                      l10n,
                      en: 'Arrival stop',
                      am: 'የመድረሻ ጣቢያ',
                      om: 'Buufata gahumsaa',
                      ti: 'መበጽሒ ጣብያ',
                    ),
                    value: destination,
                  ),
                  const Divider(height: 24),
                  _InfoRow(
                    label: _tr(
                      l10n,
                      en: 'Scheduled arrival',
                      am: 'የታቀደ የመድረሻ ሰዓት',
                      om: 'Sa\'aatii gahumsaa karoorfame',
                      ti: 'ዝተመደበ ሰዓት መበጽሒ',
                    ),
                    value: _formatDateTime(
                      context,
                      trip.scheduledArrivalAt,
                      l10n,
                    ),
                  ),
                  if (trip.actualDepartureAt != null) ...<Widget>[
                    const Divider(height: 24),
                    _InfoRow(
                      label: _tr(
                        l10n,
                        en: 'Actual departure',
                        am: 'ትክክለኛ የመነሻ ሰዓት',
                        om: "Sa'aatii ka'umsaa dhugaa",
                        ti: 'ሓቀኛ ሰዓት መበገሲ',
                      ),
                      value: _formatDateTime(
                        context,
                        trip.actualDepartureAt,
                        l10n,
                      ),
                    ),
                  ],
                  if (trip.actualArrivalAt != null) ...<Widget>[
                    const Divider(height: 24),
                    _InfoRow(
                      label: _tr(
                        l10n,
                        en: 'Actual arrival',
                        am: 'ትክክለኛ የመድረሻ ሰዓት',
                        om: 'Sa\'aatii gahumsaa dhugaa',
                        ti: 'ሓቀኛ ሰዓት መበጽሒ',
                      ),
                      value: _formatDateTime(
                        context,
                        trip.actualArrivalAt,
                        l10n,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trip.notes != null &&
                trip.notes!.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 16),
              _TripSectionCard(
                title: _tr(
                  l10n,
                  en: 'Trip Notes',
                  am: 'የጉዞ ማስታወሻዎች',
                  om: 'Yaadannoo Imalaa',
                  ti: 'መዘከርታ ጉዕዞ',
                ),
                icon: Icons.notes_rounded,
                child: SelectableText(
                  trip.notes!.trim(),
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                ),
              ),
            ],
            const SizedBox(height: 16),
            _TechnicalReferencesCard(
              title: _tr(
                l10n,
                en: 'Technical IDs & References',
                am: 'ቴክኒካዊ መለያዎች እና ማጣቀሻዎች',
                om: 'Eenyummeessitoota Teeknikaa fi Wabiiwwan',
                ti: 'ቴክኒካዊ መለለዪታትን መወከሲታትን',
              ),
              copyTooltipPrefix: _tr(
                l10n,
                en: 'Copy',
                am: 'ቅዳ',
                om: 'Garagalchi',
                ti: 'ቅዳሕ',
              ),
              tripIdLabel: _tr(
                l10n,
                en: 'Trip ID',
                am: 'የጉዞ መለያ',
                om: 'ID Imalaa',
                ti: 'መለለዪ ጉዕዞ',
              ),
              routeIdLabel: _tr(
                l10n,
                en: 'Route ID',
                am: 'የመስመር መለያ',
                om: 'ID Daandii',
                ti: 'መለለዪ መስመር',
              ),
              vehicleIdLabel: _tr(
                l10n,
                en: 'Vehicle ID',
                am: 'የተሽከርካሪ መለያ',
                om: 'ID Konkolaataa',
                ti: 'መለለዪ ተሽከርካሪ',
              ),
              departureStopIdLabel: _tr(
                l10n,
                en: 'Departure stop ID',
                am: 'የመነሻ ጣቢያ መለያ',
                om: "ID Buufata Ka'umsaa",
                ti: 'መለለዪ መበገሲ ጣብያ',
              ),
              arrivalStopIdLabel: _tr(
                l10n,
                en: 'Arrival stop ID',
                am: 'የመድረሻ ጣቢያ መለያ',
                om: 'ID Buufata Gahumsaa',
                ti: 'መለለዪ መበጽሒ ጣብያ',
              ),
              driverIdLabel: _tr(
                l10n,
                en: 'Driver ID',
                am: 'የአሽከርካሪ መለያ',
                om: 'ID Konkolaachisaa',
                ti: 'መለለዪ ዘዋሪ',
              ),
              tripId: trip.id,
              routeId: trip.routeId,
              vehicleId: trip.vehicleId,
              departureStopId: trip.departureStopId,
              arrivalStopId: trip.arrivalStopId,
              driverId: driverId,
              onCopy: (String label, String value) =>
                  _copyReference(context, label, value),
            ),
            if (!_canBook) ...<Widget>[
              const SizedBox(height: 16),
              _NoticeCard(
                icon: Icons.info_outline_rounded,
                title: _tr(
                  l10n,
                  en: 'Booking Status',
                  am: 'የቦታ ማስያዝ ሁኔታ',
                  om: 'Haala Qabiinsaa',
                  ti: 'ኩነታት ምሓዝ ቦታ',
                ),
                message: unavailableReason,
                isWarning: trip.isCancelled,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RouteHeroCard extends StatelessWidget {
  const _RouteHeroCard({
    required this.origin,
    required this.destination,
    required this.routePrefixLabel,
    required this.routeLabel,
    required this.statusLabel,
    required this.statusColor,
    required this.fareText,
    required this.availableSeatsText,
    required this.fareLabel,
    required this.seatsLabel,
  });

  final String origin;
  final String destination;
  final String routePrefixLabel;
  final String routeLabel;
  final String statusLabel;
  final Color statusColor;
  final String fareText;
  final String availableSeatsText;
  final String fareLabel;
  final String seatsLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.8)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text(
                    '$origin → $destination',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    statusLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '$routePrefixLabel: $routeLabel',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: _HeroMetricTile(
                    icon: Icons.payments_outlined,
                    label: fareLabel,
                    value: fareText,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _HeroMetricTile(
                    icon: Icons.event_seat_outlined,
                    label: seatsLabel,
                    value: availableSeatsText,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroMetricTile extends StatelessWidget {
  const _HeroMetricTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: colors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TripSectionCard extends StatelessWidget {
  const _TripSectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.8)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 20, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _TechnicalReferencesCard extends StatelessWidget {
  const _TechnicalReferencesCard({
    required this.title,
    required this.copyTooltipPrefix,
    required this.tripIdLabel,
    required this.routeIdLabel,
    required this.vehicleIdLabel,
    required this.departureStopIdLabel,
    required this.arrivalStopIdLabel,
    required this.driverIdLabel,
    required this.tripId,
    required this.routeId,
    required this.vehicleId,
    required this.departureStopId,
    required this.arrivalStopId,
    required this.driverId,
    required this.onCopy,
  });

  final String title;
  final String copyTooltipPrefix;
  final String tripIdLabel;
  final String routeIdLabel;
  final String vehicleIdLabel;
  final String departureStopIdLabel;
  final String arrivalStopIdLabel;
  final String driverIdLabel;
  final String tripId;
  final String? routeId;
  final String? vehicleId;
  final String departureStopId;
  final String arrivalStopId;
  final String? driverId;
  final void Function(String label, String value) onCopy;

  @override
  Widget build(BuildContext context) {
    final List<({String label, String value})> items =
        <({String label, String value})>[
          if (tripId.trim().isNotEmpty)
            (label: tripIdLabel, value: tripId.trim()),
          if (routeId != null && routeId!.trim().isNotEmpty)
            (label: routeIdLabel, value: routeId!.trim()),
          if (vehicleId != null && vehicleId!.trim().isNotEmpty)
            (label: vehicleIdLabel, value: vehicleId!.trim()),
          if (departureStopId.trim().isNotEmpty)
            (label: departureStopIdLabel, value: departureStopId.trim()),
          if (arrivalStopId.trim().isNotEmpty)
            (label: arrivalStopIdLabel, value: arrivalStopId.trim()),
          if (driverId != null && driverId!.trim().isNotEmpty)
            (label: driverIdLabel, value: driverId!.trim()),
        ];

    if (items.isEmpty) return const SizedBox.shrink();

    return _TripSectionCard(
      title: title,
      icon: Icons.tag_rounded,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < items.length; i++) ...<Widget>[
            if (i > 0) const Divider(height: 18),
            _ReferenceRow(
              label: items[i].label,
              value: items[i].value,
              copyTooltip: '$copyTooltipPrefix ${items[i].label}',
              onCopy: () => onCopy(items[i].label, items[i].value),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReferenceRow extends StatelessWidget {
  const _ReferenceRow({
    required this.label,
    required this.value,
    required this.copyTooltip,
    required this.onCopy,
  });

  final String label;
  final String value;
  final String copyTooltip;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              SelectableText(
                value,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: copyTooltip,
          onPressed: onCopy,
          icon: Icon(Icons.copy_rounded, size: 18, color: colors.primary),
        ),
      ],
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.isWarning,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Color accent = isWarning ? colors.error : colors.primary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurface,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
