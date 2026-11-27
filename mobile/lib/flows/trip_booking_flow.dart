/// SmartTrip Ethiopia
///
/// Production-oriented trip booking orchestration flow.
///
/// Responsibilities:
/// - Load authoritative seat inventory through BookingService.
/// - Sort and convert backend seat records into SeatInfo objects in 2+2 order.
/// - Preserve seat IDs, labels, and per-seat fares.
/// - Navigate from seat selection to passenger and booking details.
/// - Submit booking requests through BookingService.
/// - Return a normalized booking result to BookingScreen.
///
/// Important:
/// The backend remains authoritative for seat availability, pricing,
/// booking validation, and final booking creation.

library;

import 'package:flutter/material.dart';

import '../screens/booking_screen.dart';
import '../screens/seat_selection_screen.dart';
import '../services/booking_service.dart';

class TripBookingFlow extends StatefulWidget {
  const TripBookingFlow({
    super.key,
    required this.tripId,
    required this.tripTitle,
    required this.origin,
    required this.destination,
    required this.departureAt,
    required this.farePerSeat,
    required this.bookingService,
    this.currency = 'ETB',
    this.maxSelectableSeats = 6,
    this.serviceFee = 0,
    this.discountAmount = 0,
  });

  /// Unique backend trip identifier.
  final String tripId;

  /// Human-readable trip title.
  final String tripTitle;

  /// Departure location.
  final String origin;

  /// Arrival location.
  final String destination;

  /// Scheduled trip departure date and time.
  final DateTime departureAt;

  /// Display fare per seat.
  ///
  /// This is an estimate for the UI.
  /// The backend determines the final booking amount.
  final double farePerSeat;

  /// Existing booking API service.
  final BookingService bookingService;

  /// Display currency.
  final String currency;

  /// Maximum number of seats a passenger may select.
  final int maxSelectableSeats;

  /// Optional display service fee.
  final double serviceFee;

  /// Optional display discount.
  final double discountAmount;

  @override
  State<TripBookingFlow> createState() => _TripBookingFlowState();
}

class _TripBookingFlowState extends State<TripBookingFlow> {
  static final RegExp _seatLabelPattern = RegExp(
    r'^\s*(\d+)\s*([A-Za-z]+)\s*$',
  );

  /// Keeps the latest seat labels and fares for the booking summary.
  final Map<String, String> _seatLabelsById = <String, String>{};
  final Map<String, double> _seatFaresById = <String, double>{};

  bool _bookingNavigationInProgress = false;

  @override
  void initState() {
    super.initState();
    _validateConfiguration();
  }

  /// Performs basic configuration validation before loading inventory.
  void _validateConfiguration() {
    if (widget.tripId.trim().isEmpty) {
      throw ArgumentError.value(
        widget.tripId,
        'tripId',
        'Trip ID must not be empty.',
      );
    }

    if (widget.tripTitle.trim().isEmpty) {
      throw ArgumentError.value(
        widget.tripTitle,
        'tripTitle',
        'Trip title must not be empty.',
      );
    }

    if (widget.origin.trim().isEmpty || widget.destination.trim().isEmpty) {
      throw ArgumentError('Trip origin and destination must not be empty.');
    }

    if (!widget.farePerSeat.isFinite || widget.farePerSeat < 0) {
      throw ArgumentError.value(
        widget.farePerSeat,
        'farePerSeat',
        'Fare must be a valid non-negative amount.',
      );
    }

    if (widget.maxSelectableSeats < 1) {
      throw ArgumentError.value(
        widget.maxSelectableSeats,
        'maxSelectableSeats',
        'At least one selectable seat is required.',
      );
    }

    if (!widget.serviceFee.isFinite || widget.serviceFee < 0) {
      throw ArgumentError.value(
        widget.serviceFee,
        'serviceFee',
        'Service fee must be a valid non-negative amount.',
      );
    }

    if (!widget.discountAmount.isFinite || widget.discountAmount < 0) {
      throw ArgumentError.value(
        widget.discountAmount,
        'discountAmount',
        'Discount must be a valid non-negative amount.',
      );
    }

    if (widget.currency.trim().isEmpty) {
      throw ArgumentError.value(
        widget.currency,
        'currency',
        'Currency must not be empty.',
      );
    }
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

  int _compareSeatInfo(SeatInfo a, SeatInfo b) {
    final rowA = a.row ?? _parseRow(a.label);
    final rowB = b.row ?? _parseRow(b.label);
    final rowCmp = rowA.compareTo(rowB);
    if (rowCmp != 0) return rowCmp;

    final colA = a.column ?? _parseColumnOrder(a.label);
    final colB = b.column ?? _parseColumnOrder(b.label);
    final colCmp = colA.compareTo(colB);
    if (colCmp != 0) return colCmp;

    return a.label.compareTo(b.label);
  }

  /// Loads the current inventory from the backend, sorts it in 2+2 coach order,
  /// and maps it to [SeatInfo].
  Future<List<SeatInfo>> _loadSeats(String tripId) async {
    if (tripId != widget.tripId) {
      throw BookingServiceException(
        message: 'The requested trip does not match this booking flow.',
      );
    }

    final TripSeatInventory inventory = await widget.bookingService
        .loadTripSeatInventory(tripId);

    if (inventory.tripId != widget.tripId) {
      throw BookingServiceException(
        message: 'The backend returned seat inventory for another trip.',
      );
    }

    final double resolvedBaseFare = widget.farePerSeat > 0
        ? widget.farePerSeat
        : (inventory.baseFare > 0 ? inventory.baseFare : 0.0);

    final Map<String, String> labels = <String, String>{};
    final Map<String, double> fares = <String, double>{};
    final List<SeatInfo> result = <SeatInfo>[];

    for (final BookingSeat seat in inventory.seats) {
      final String id = seat.id.trim();
      final String label = seat.seatLabel.trim().toUpperCase();

      if (id.isEmpty || label.isEmpty) {
        throw BookingServiceException(
          message: 'The backend returned a seat with a missing ID or label.',
        );
      }

      if (labels.containsKey(id)) {
        throw BookingServiceException(
          message: 'The backend returned duplicate seat IDs.',
        );
      }

      labels[id] = label;

      final double extraFare = seat.extraFare;

      if (!extraFare.isFinite || extraFare < 0) {
        throw BookingServiceException(
          message: 'The backend returned an invalid extra seat fare.',
        );
      }

      final bool isVipRow1 = _parseRow(label) == 1;
      final double effectiveSurcharge = extraFare > 0
          ? extraFare
          : (isVipRow1 ? 50.0 : 0.0);
      final double effectiveFare = resolvedBaseFare + effectiveSurcharge;

      if (!effectiveFare.isFinite || effectiveFare < 0) {
        throw BookingServiceException(
          message: 'The backend returned an invalid seat price.',
        );
      }

      fares[id] = effectiveFare;

      result.add(
        SeatInfo(
          id: id,
          label: label,
          isAvailable: seat.isAvailable,
          row: _parseRow(label),
          column: _parseColumnOrder(label),
          fare: effectiveFare,
        ),
      );
    }

    result.sort(_compareSeatInfo);

    _seatLabelsById
      ..clear()
      ..addAll(labels);

    _seatFaresById
      ..clear()
      ..addAll(fares);

    return List<SeatInfo>.unmodifiable(result);
  }

  /// Opens the passenger and booking details screen after seat selection.
  Future<void> _continueToBooking(List<String> selectedSeatIds) async {
    if (_bookingNavigationInProgress) {
      return;
    }

    if (selectedSeatIds.isEmpty) {
      _showMessage('Please select at least one seat.');
      return;
    }

    final List<String> normalizedSeatIds = selectedSeatIds
        .map((String id) => id.trim())
        .toList(growable: false);

    if (normalizedSeatIds.any((String id) => id.isEmpty)) {
      _showMessage('Invalid seat selection. Please try again.');
      return;
    }

    if (normalizedSeatIds.toSet().length != normalizedSeatIds.length) {
      _showMessage('Duplicate seats are not allowed.');
      return;
    }

    if (normalizedSeatIds.length > widget.maxSelectableSeats) {
      _showMessage('You can select up to ${widget.maxSelectableSeats} seats.');
      return;
    }

    final List<String> selectedLabels = normalizedSeatIds
        .map((String id) => _seatLabelsById[id] ?? id)
        .toList(growable: false);

    final List<double> selectedFares = normalizedSeatIds
        .map((String id) {
          final mappedFare = _seatFaresById[id];
          if (mappedFare != null) return mappedFare;
          final label = _seatLabelsById[id] ?? '';
          final isVip = _parseRow(label) == 1;
          return widget.farePerSeat + (isVip ? 50.0 : 0.0);
        })
        .toList(growable: false);

    final double effectiveFarePerSeat = selectedFares.isNotEmpty
        ? selectedFares.first
        : widget.farePerSeat;

    _bookingNavigationInProgress = true;

    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) {
            return BookingScreen(
              tripId: widget.tripId,
              tripTitle: widget.tripTitle,
              origin: widget.origin,
              destination: widget.destination,
              departureAt: widget.departureAt,
              selectedSeatIds: List<String>.unmodifiable(normalizedSeatIds),
              selectedSeatLabels: List<String>.unmodifiable(selectedLabels),
              selectedSeatFares: List<double>.unmodifiable(selectedFares),
              farePerSeat: effectiveFarePerSeat,
              currency: widget.currency,
              serviceFee: widget.serviceFee,
              discountAmount: widget.discountAmount,
              onSubmitBooking: _submitBooking,
            );
          },
        ),
      );
    } finally {
      _bookingNavigationInProgress = false;
    }
  }

  /// Sends the booking request to the backend.
  Future<BookingSubmissionResult> _submitBooking(
    BookingSubmissionRequest request,
  ) async {
    if (request.tripId != widget.tripId) {
      throw BookingServiceException(
        message: 'Booking request trip ID does not match the selected trip.',
      );
    }

    final List<String> seatIds = request.seatIds
        .map((String id) => id.trim())
        .toList(growable: false);

    if (seatIds.isEmpty) {
      throw BookingServiceException(
        message: 'At least one seat must be selected.',
      );
    }

    if (seatIds.any((String id) => id.isEmpty)) {
      throw BookingServiceException(message: 'Invalid seat ID was submitted.');
    }

    if (seatIds.toSet().length != seatIds.length) {
      throw BookingServiceException(
        message: 'Duplicate seat IDs are not allowed.',
      );
    }

    if (seatIds.length > widget.maxSelectableSeats) {
      throw BookingServiceException(
        message: 'The selected seat count exceeds the allowed limit.',
      );
    }

    final BookingCreateRequest createRequest = BookingCreateRequest(
      tripId: widget.tripId,
      seatIds: List<String>.unmodifiable(seatIds),
      passengerName: request.passengerName.trim(),
      passengerPhone: request.passengerPhone.trim(),
      passengerEmail: request.passengerEmail?.trim().isEmpty ?? true
          ? null
          : request.passengerEmail!.trim(),
    );

    final BookingRecord booking = await widget.bookingService.createBooking(
      createRequest,
    );

    return BookingSubmissionResult(
      bookingId: booking.id,
      status: booking.status,
      reference: booking.bookingReference,
      message: 'Your booking request was processed successfully.',
    );
  }

  /// Displays a user-friendly message.
  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: SeatSelectionScreen(
        tripId: widget.tripId,
        loadSeats: _loadSeats,
        onContinue: _continueToBooking,
        currency: widget.currency,
        farePerSeat: widget.farePerSeat,
        serviceFee: widget.serviceFee,
        discountAmount: widget.discountAmount,
        maxSelectableSeats: widget.maxSelectableSeats,
      ),
    );
  }
}
