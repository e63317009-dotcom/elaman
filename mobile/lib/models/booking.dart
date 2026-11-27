/// SmartTrip Ethiopia — Booking domain model.
///
/// Responsibilities:
/// - Represent a passenger booking in the mobile application.
/// - Parse and serialize API JSON.
/// - Validate data received from the API.
/// - Provide immutable updates through [copyWith].

library;

/// - Represent a passenger booking in the mobile application.
/// - Parse and serialize API JSON.
/// - Validate data received from the API.
/// - Provide immutable updates through [copyWith].
///
/// Architecture:
/// This model must not perform HTTP requests, database writes, payment
/// processing, or booking confirmation. Those responsibilities belong
/// to the repository, backend, and application/service layers.

import 'dart:convert';

/// Lifecycle of a booking.
enum BookingStatus { pending, confirmed, cancelled, completed, expired }

/// Payment lifecycle associated with a booking.
enum BookingPaymentStatus {
  pending,
  processing,
  paid,
  failed,
  cancelled,
  refunded,
}

/// A validated, immutable booking.
final class Booking {
  const Booking({
    required this.id,
    required this.bookingReference,
    required this.userId,
    required this.routeId,
    required this.origin,
    required this.destination,
    required this.departureTime,
    required this.passengerCount,
    required this.totalAmount,
    required this.currency,
    required this.status,
    required this.paymentStatus,
    required this.createdAt,
    this.arrivalTime,
    this.busId,
    this.paymentId,
    this.ticketNumber,
    this.seatNumbers = const <String>[],
    this.notes,
    this.updatedAt,
  });

  /// Database/API identifier.
  final String id;

  /// Human-readable booking reference shown to the passenger.
  final String bookingReference;

  /// ID of the passenger account that owns this booking.
  final String userId;

  /// ID of the selected route.
  final String routeId;

  /// Departure location name.
  final String origin;

  /// Destination location name.
  final String destination;

  /// Scheduled departure instant.
  final DateTime departureTime;

  /// Scheduled arrival instant, if available.
  final DateTime? arrivalTime;

  /// Associated bus identifier, if assigned.
  final String? busId;

  /// Number of passengers covered by the booking.
  final int passengerCount;

  /// Total booking amount, represented as a decimal Dart number.
  ///
  /// For financial calculations, the backend should use Decimal or integer
  /// minor units to avoid floating-point rounding errors.
  final double totalAmount;

  /// ISO 4217 currency code, such as ETB.
  final String currency;

  /// Booking lifecycle status.
  final BookingStatus status;

  /// Payment lifecycle status.
  final BookingPaymentStatus paymentStatus;

  /// Associated payment identifier, if one exists.
  final String? paymentId;

  /// Electronic ticket number, if a ticket has been issued.
  final String? ticketNumber;

  /// Assigned seats, if applicable.
  final List<String> seatNumbers;

  /// Optional passenger or booking notes.
  final String? notes;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Most recent update timestamp, if available.
  final DateTime? updatedAt;

  /// Whether this booking has been cancelled.
  ///
  /// This is informational only. It does not authorize cancellation.
  bool get isCancelled => status == BookingStatus.cancelled;

  /// Whether the backend reports this booking as confirmed.
  bool get isConfirmed => status == BookingStatus.confirmed;

  /// Whether payment has been marked as paid.
  ///
  /// Always use the backend as the authority for payment verification.
  bool get isPaid => paymentStatus == BookingPaymentStatus.paid;

  /// Whether an electronic ticket number is available.
  bool get hasTicket => ticketNumber != null && ticketNumber!.trim().isNotEmpty;

  /// Create a booking from decoded API JSON.
  ///
  /// Supports common snake_case API fields and camelCase alternatives.
  /// Invalid required fields cause a [FormatException].
  factory Booking.fromJson(Map<String, dynamic> json) {
    final id = _requiredString(json, 'id', aliases: const ['booking_id']);

    final reference = _requiredString(
      json,
      'booking_reference',
      aliases: const ['bookingReference', 'reference'],
    );

    final userId = _requiredString(
      json,
      'user_id',
      aliases: const ['userId', 'passenger_id', 'passengerId'],
    );

    final routeId = _requiredString(
      json,
      'route_id',
      aliases: const ['routeId'],
    );

    final origin = _requiredString(
      json,
      'origin',
      aliases: const ['origin_name', 'originName', 'departure_location'],
    );

    final destination = _requiredString(
      json,
      'destination',
      aliases: const [
        'destination_name',
        'destinationName',
        'arrival_location',
      ],
    );

    final departureTime = _requiredDateTime(
      json,
      'departure_time',
      aliases: const ['departureTime', 'departure_at'],
    );

    final passengerCount = _requiredInt(
      json,
      'passenger_count',
      aliases: const ['passengerCount', 'number_of_passengers'],
    );

    final totalAmount = _requiredAmount(
      json,
      'total_amount',
      aliases: const ['totalAmount', 'amount', 'total_price'],
    );

    final currency = _requiredString(
      json,
      'currency',
      aliases: const ['currency_code', 'currencyCode'],
    ).toUpperCase();

    final status = _parseBookingStatus(
      _requiredString(json, 'status', aliases: const ['booking_status']),
    );

    final paymentStatus = _parsePaymentStatus(
      _requiredString(json, 'payment_status', aliases: const ['paymentStatus']),
    );

    final createdAt = _requiredDateTime(
      json,
      'created_at',
      aliases: const ['createdAt'],
    );

    final arrivalTime = _optionalDateTime(
      json,
      'arrival_time',
      aliases: const ['arrivalTime', 'arrival_at'],
    );

    if (arrivalTime != null && arrivalTime.isBefore(departureTime)) {
      throw const FormatException(
        'arrival_time cannot be earlier than departure_time.',
      );
    }

    final seatNumbers = _parseSeatNumbers(
      _firstValue(json, 'seat_numbers', const ['seatNumbers', 'seats']),
    );

    final booking = Booking(
      id: id,
      bookingReference: reference,
      userId: userId,
      routeId: routeId,
      origin: origin,
      destination: destination,
      departureTime: departureTime,
      arrivalTime: arrivalTime,
      busId: _optionalString(json, 'bus_id', aliases: const ['busId']),
      passengerCount: passengerCount,
      totalAmount: totalAmount,
      currency: currency,
      status: status,
      paymentStatus: paymentStatus,
      paymentId: _optionalString(
        json,
        'payment_id',
        aliases: const ['paymentId'],
      ),
      ticketNumber: _optionalString(
        json,
        'ticket_number',
        aliases: const ['ticketNumber'],
      ),
      seatNumbers: seatNumbers,
      notes: _optionalString(json, 'notes'),
      createdAt: createdAt,
      updatedAt: _optionalDateTime(
        json,
        'updated_at',
        aliases: const ['updatedAt'],
      ),
    );

    booking.validate();
    return booking;
  }

  /// Validate the model's business-independent data constraints.
  ///
  /// This does not replace server-side authorization or business rules.
  void validate() {
    _validateNonEmpty(id, 'id');
    _validateNonEmpty(bookingReference, 'bookingReference');
    _validateNonEmpty(userId, 'userId');
    _validateNonEmpty(routeId, 'routeId');
    _validateNonEmpty(origin, 'origin');
    _validateNonEmpty(destination, 'destination');

    if (origin.toLowerCase() == destination.toLowerCase()) {
      throw const FormatException('origin and destination must be different.');
    }

    if (passengerCount < 1 || passengerCount > 100) {
      throw const FormatException('passengerCount must be between 1 and 100.');
    }

    if (!totalAmount.isFinite || totalAmount < 0) {
      throw const FormatException(
        'totalAmount must be a finite, non-negative number.',
      );
    }

    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw const FormatException(
        'currency must be a three-letter uppercase currency code.',
      );
    }

    if (arrivalTime != null && arrivalTime!.isBefore(departureTime)) {
      throw const FormatException(
        'arrivalTime cannot be earlier than departureTime.',
      );
    }

    if (seatNumbers.any((seat) => seat.trim().isEmpty)) {
      throw const FormatException('seatNumbers cannot contain empty values.');
    }

    if (seatNumbers.length > passengerCount) {
      throw const FormatException(
        'There cannot be more assigned seats than passengers.',
      );
    }
  }

  /// Convert the booking into JSON suitable for the API.
  ///
  /// Enum values use snake_case-compatible lowercase strings.
  /// DateTime values are serialized as UTC ISO 8601 timestamps.
  Map<String, dynamic> toJson() {
    validate();

    return <String, dynamic>{
      'id': id,
      'booking_reference': bookingReference,
      'user_id': userId,
      'route_id': routeId,
      'origin': origin,
      'destination': destination,
      'departure_time': departureTime.toUtc().toIso8601String(),
      'arrival_time': arrivalTime?.toUtc().toIso8601String(),
      'bus_id': busId,
      'passenger_count': passengerCount,
      'total_amount': totalAmount,
      'currency': currency,
      'status': status.name,
      'payment_status': paymentStatus.name,
      'payment_id': paymentId,
      'ticket_number': ticketNumber,
      'seat_numbers': List<String>.unmodifiable(seatNumbers),
      'notes': notes,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt?.toUtc().toIso8601String(),
    };
  }

  /// Decode a JSON string directly into a booking.
  factory Booking.fromJsonString(String source) {
    final Object? decoded;

    try {
      decoded = jsonDecode(source);
    } on FormatException {
      rethrow;
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Booking JSON must be an object.');
    }

    return Booking.fromJson(decoded);
  }

  /// Encode this booking as a JSON string.
  String toJsonString() => jsonEncode(toJson());

  /// Create a modified immutable copy of this booking.
  ///
  /// Nullable properties can be explicitly cleared with clearArrivalTime,
  /// clearBusId, clearPaymentId, clearTicketNumber, clearNotes, and
  /// clearUpdatedAt. Without those flags, null means "keep existing value".
  Booking copyWith({
    String? id,
    String? bookingReference,
    String? userId,
    String? routeId,
    String? origin,
    String? destination,
    DateTime? departureTime,
    DateTime? arrivalTime,
    bool clearArrivalTime = false,
    String? busId,
    bool clearBusId = false,
    int? passengerCount,
    double? totalAmount,
    String? currency,
    BookingStatus? status,
    BookingPaymentStatus? paymentStatus,
    String? paymentId,
    bool clearPaymentId = false,
    String? ticketNumber,
    bool clearTicketNumber = false,
    List<String>? seatNumbers,
    String? notes,
    bool clearNotes = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearUpdatedAt = false,
  }) {
    final copy = Booking(
      id: id ?? this.id,
      bookingReference: bookingReference ?? this.bookingReference,
      userId: userId ?? this.userId,
      routeId: routeId ?? this.routeId,
      origin: origin ?? this.origin,
      destination: destination ?? this.destination,
      departureTime: departureTime ?? this.departureTime,
      arrivalTime: clearArrivalTime ? null : arrivalTime ?? this.arrivalTime,
      busId: clearBusId ? null : busId ?? this.busId,
      passengerCount: passengerCount ?? this.passengerCount,
      totalAmount: totalAmount ?? this.totalAmount,
      currency: currency ?? this.currency,
      status: status ?? this.status,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paymentId: clearPaymentId ? null : paymentId ?? this.paymentId,
      ticketNumber: clearTicketNumber
          ? null
          : ticketNumber ?? this.ticketNumber,
      seatNumbers: List<String>.unmodifiable(seatNumbers ?? this.seatNumbers),
      notes: clearNotes ? null : notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: clearUpdatedAt ? null : updatedAt ?? this.updatedAt,
    );

    copy.validate();
    return copy;
  }

  /// Convert a booking status to a user-friendly display label.
  String get statusLabel => switch (status) {
    BookingStatus.pending => 'Pending',
    BookingStatus.confirmed => 'Confirmed',
    BookingStatus.cancelled => 'Cancelled',
    BookingStatus.completed => 'Completed',
    BookingStatus.expired => 'Expired',
  };

  /// Convert payment status to a user-friendly display label.
  String get paymentStatusLabel => switch (paymentStatus) {
    BookingPaymentStatus.pending => 'Pending',
    BookingPaymentStatus.processing => 'Processing',
    BookingPaymentStatus.paid => 'Paid',
    BookingPaymentStatus.failed => 'Failed',
    BookingPaymentStatus.cancelled => 'Cancelled',
    BookingPaymentStatus.refunded => 'Refunded',
  };

  @override
  String toString() {
    return 'Booking('
        'id: $id, '
        'bookingReference: $bookingReference, '
        'status: ${status.name}, '
        'paymentStatus: ${paymentStatus.name}'
        ')';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is Booking &&
        other.id == id &&
        other.bookingReference == bookingReference &&
        other.userId == userId &&
        other.routeId == routeId &&
        other.origin == origin &&
        other.destination == destination &&
        other.departureTime == departureTime &&
        other.arrivalTime == arrivalTime &&
        other.busId == busId &&
        other.passengerCount == passengerCount &&
        other.totalAmount == totalAmount &&
        other.currency == currency &&
        other.status == status &&
        other.paymentStatus == paymentStatus &&
        other.paymentId == paymentId &&
        other.ticketNumber == ticketNumber &&
        _listEquals(other.seatNumbers, seatNumbers) &&
        other.notes == notes &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    bookingReference,
    userId,
    routeId,
    origin,
    destination,
    departureTime,
    arrivalTime,
    busId,
    passengerCount,
    totalAmount,
    currency,
    status,
    paymentStatus,
    paymentId,
    ticketNumber,
    Object.hashAll(seatNumbers),
    notes,
    createdAt,
    updatedAt,
  );
}

// ---------------------------------------------------------------------------
// Private parsing helpers
// ---------------------------------------------------------------------------

Object? _firstValue(
  Map<String, dynamic> json,
  String key,
  List<String> aliases,
) {
  if (json.containsKey(key)) return json[key];

  for (final alias in aliases) {
    if (json.containsKey(alias)) return json[alias];
  }

  return null;
}

String _requiredString(
  Map<String, dynamic> json,
  String key, {
  List<String> aliases = const [],
}) {
  final value = _firstValue(json, key, aliases);

  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Missing or invalid required string: $key.');
  }

  return value.trim();
}

String? _optionalString(
  Map<String, dynamic> json,
  String key, {
  List<String> aliases = const [],
}) {
  final value = _firstValue(json, key, aliases);

  if (value == null) return null;

  if (value is! String) {
    throw FormatException('Expected a string or null for $key.');
  }

  final normalized = value.trim();
  return normalized.isEmpty ? null : normalized;
}

int _requiredInt(
  Map<String, dynamic> json,
  String key, {
  List<String> aliases = const [],
}) {
  final value = _firstValue(json, key, aliases);

  if (value is int) return value;

  if (value is num && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }

  if (value is String) {
    final parsed = int.tryParse(value.trim());
    if (parsed != null) return parsed;
  }

  throw FormatException('Missing or invalid integer: $key.');
}

double _requiredAmount(
  Map<String, dynamic> json,
  String key, {
  List<String> aliases = const [],
}) {
  final value = _firstValue(json, key, aliases);

  double? parsed;

  if (value is num) {
    parsed = value.toDouble();
  } else if (value is String) {
    parsed = double.tryParse(value.trim());
  }

  if (parsed == null || !parsed.isFinite || parsed < 0) {
    throw FormatException('Missing or invalid non-negative amount: $key.');
  }

  return parsed;
}

DateTime _requiredDateTime(
  Map<String, dynamic> json,
  String key, {
  List<String> aliases = const [],
}) {
  final value = _firstValue(json, key, aliases);

  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Missing or invalid date-time: $key.');
  }

  final parsed = DateTime.tryParse(value.trim());

  if (parsed == null) {
    throw FormatException('Invalid ISO 8601 date-time for $key.');
  }

  return parsed.toUtc();
}

DateTime? _optionalDateTime(
  Map<String, dynamic> json,
  String key, {
  List<String> aliases = const [],
}) {
  final value = _firstValue(json, key, aliases);

  if (value == null || value == '') return null;

  if (value is! String) {
    throw FormatException('Expected an ISO 8601 string or null for $key.');
  }

  final parsed = DateTime.tryParse(value.trim());

  if (parsed == null) {
    throw FormatException('Invalid ISO 8601 date-time for $key.');
  }

  return parsed.toUtc();
}

BookingStatus _parseBookingStatus(String value) {
  final normalized = value.trim().toLowerCase().replaceAll('-', '_');

  return switch (normalized) {
    'pending' => BookingStatus.pending,
    'confirmed' || 'booked' => BookingStatus.confirmed,
    'cancelled' || 'canceled' => BookingStatus.cancelled,
    'completed' || 'used' => BookingStatus.completed,
    'expired' => BookingStatus.expired,
    _ => throw FormatException('Unsupported booking status: $value.'),
  };
}

BookingPaymentStatus _parsePaymentStatus(String value) {
  final normalized = value.trim().toLowerCase().replaceAll('-', '_');

  return switch (normalized) {
    'pending' || 'unpaid' => BookingPaymentStatus.pending,
    'processing' || 'in_progress' => BookingPaymentStatus.processing,
    'paid' || 'successful' || 'completed' => BookingPaymentStatus.paid,
    'failed' || 'declined' => BookingPaymentStatus.failed,
    'cancelled' || 'canceled' => BookingPaymentStatus.cancelled,
    'refunded' => BookingPaymentStatus.refunded,
    _ => throw FormatException('Unsupported payment status: $value.'),
  };
}

List<String> _parseSeatNumbers(Object? value) {
  if (value == null) return const <String>[];

  if (value is! List) {
    throw const FormatException('seat_numbers must be a JSON array.');
  }

  final seats = <String>[];

  for (final seat in value) {
    if (seat is! String || seat.trim().isEmpty) {
      throw const FormatException(
        'Every seat number must be a non-empty string.',
      );
    }

    seats.add(seat.trim());
  }

  if (seats.toSet().length != seats.length) {
    throw const FormatException('seat_numbers cannot contain duplicates.');
  }

  return List<String>.unmodifiable(seats);
}

void _validateNonEmpty(String value, String fieldName) {
  if (value.trim().isEmpty) {
    throw FormatException('$fieldName cannot be empty.');
  }
}

bool _listEquals(List<String> first, List<String> second) {
  if (first.length != second.length) return false;

  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }

  return true;
}
