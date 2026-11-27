import 'dart:convert';

import '../core/api_client.dart';

/// ============================================================================
/// SMARTTRIP ETHIOPIA
/// Production-oriented Booking Service
/// ============================================================================

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

bool _isValidUuid(String value) => _uuidPattern.hasMatch(value.trim());

class BookingServiceException implements Exception {
  const BookingServiceException({
    required this.message,
    this.statusCode,
    this.code,
    this.cause,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final Object? cause;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNotFound => statusCode == 404;
  bool get isConflict => statusCode == 409;
  bool get isValidationError => statusCode == 422;

  @override
  String toString() {
    return 'BookingServiceException: $message'
        '${statusCode == null ? '' : ' (HTTP $statusCode)'}';
  }
}

class BookingSeat implements Comparable<BookingSeat> {
  const BookingSeat({
    required this.id,
    required this.tripId,
    required this.seatLabel,
    required this.seatStatus,
    this.seatClass,
    this.extraFare = 0,
    this.seatFare,
    this.currency = 'ETB',
  });

  static const double defaultVipExtraFare = 50.0;
  static final RegExp _seatLabelPattern = RegExp(
    r'^\s*(\d+)\s*([A-Za-z]+)\s*$',
  );

  final String id;
  final String tripId;
  final String seatLabel;
  final String seatStatus;
  final String? seatClass;
  final double extraFare;
  final double? seatFare;
  final String currency;

  String get normalizedLabel => seatLabel.trim().toUpperCase();

  bool get isVip {
    final cls = seatClass?.trim().toLowerCase();
    return cls == 'vip' || parsedRow == 1;
  }

  int get parsedRow {
    final match = _seatLabelPattern.firstMatch(seatLabel);
    if (match != null) {
      return int.tryParse(match.group(1)!) ?? 9999;
    }
    return 9999;
  }

  int get parsedColumnOrder {
    final match = _seatLabelPattern.firstMatch(seatLabel);
    final letters = match != null
        ? match.group(2)!.toUpperCase()
        : normalizedLabel;

    var value = 0;
    for (final code in letters.codeUnits) {
      if (code >= 65 && code <= 90) {
        value = value * 26 + (code - 64);
      }
    }
    return value == 0 ? 9999 : value;
  }

  double get effectiveExtraFare {
    if (extraFare > 0) return extraFare;
    if (seatClass?.trim().toLowerCase() == 'vip') {
      return defaultVipExtraFare;
    }
    return extraFare;
  }

  bool get isAvailable {
    final status = seatStatus.trim().toLowerCase();
    return status == 'available' || status == 'free';
  }

  bool get isBooked {
    final status = seatStatus.trim().toLowerCase();
    return status == 'booked' || status == 'reserved' || status == 'occupied';
  }

  bool get isUnavailable => !isAvailable;

  @override
  int compareTo(BookingSeat other) {
    final rowCmp = parsedRow.compareTo(other.parsedRow);
    if (rowCmp != 0) return rowCmp;

    final colCmp = parsedColumnOrder.compareTo(other.parsedColumnOrder);
    if (colCmp != 0) return colCmp;

    return normalizedLabel.compareTo(other.normalizedLabel);
  }

  factory BookingSeat.fromJson(Map<String, dynamic> json) {
    final id = _readString(json['id'] ?? json['trip_seat_id']);
    final tripId = _readString(json['trip_id']);
    final label = _readString(json['seat_label']).toUpperCase();
    final status = _readString(json['seat_status']).toLowerCase();
    final seatClass = _optionalString(json['seat_class'])?.toLowerCase();

    if (id.isEmpty || label.isEmpty) {
      throw const FormatException(
        'Invalid seat response: required seat fields are missing.',
      );
    }

    final rawExtraFare = _readDouble(json['extra_fare']);
    final resolvedExtraFare = rawExtraFare > 0
        ? rawExtraFare
        : (seatClass == 'vip' ? defaultVipExtraFare : rawExtraFare);

    final parsedSeatFare = json.containsKey('seat_price')
        ? _readDouble(json['seat_price'])
        : null;

    return BookingSeat(
      id: id,
      tripId: tripId,
      seatLabel: label,
      seatStatus: status.isEmpty ? 'unknown' : status,
      seatClass: seatClass,
      extraFare: resolvedExtraFare,
      seatFare: parsedSeatFare,
      currency: _readString(json['currency']).isEmpty
          ? 'ETB'
          : _readString(json['currency']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'trip_id': tripId,
      'seat_label': normalizedLabel,
      'seat_status': seatStatus,
      'seat_class': seatClass,
      'extra_fare': effectiveExtraFare,
      if (seatFare != null) 'seat_price': seatFare,
      'currency': currency,
    };
  }
}

class TripSeatInventory {
  const TripSeatInventory({
    required this.tripId,
    required this.currency,
    required this.baseFare,
    required this.seatCount,
    required this.seats,
  });

  final String tripId;
  final String currency;
  final double baseFare;
  final int seatCount;
  final List<BookingSeat> seats;

  int get availableSeatCount => seats.where((seat) => seat.isAvailable).length;
  int get bookedSeatCount => seats.where((seat) => seat.isBooked).length;

  factory TripSeatInventory.fromJson(Map<String, dynamic> json) {
    final rawSeats = json['seats'];

    if (rawSeats is! List) {
      throw const FormatException(
        'Invalid seat inventory response: seats must be a list.',
      );
    }

    final seats = rawSeats.map((item) {
      if (item is! Map) {
        throw const FormatException('Invalid seat item.');
      }

      return BookingSeat.fromJson(Map<String, dynamic>.from(item));
    }).toList()..sort();

    return TripSeatInventory(
      tripId: _readString(json['trip_id']),
      currency: _readString(json['currency']).isEmpty
          ? 'ETB'
          : _readString(json['currency']),
      baseFare: _readDouble(json['base_fare']),
      seatCount: _readInt(json['seat_count'], fallback: seats.length),
      seats: List.unmodifiable(seats),
    );
  }
}

class BookingCreateRequest {
  const BookingCreateRequest({
    required this.tripId,
    required this.seatIds,
    required this.passengerName,
    required this.passengerPhone,
    this.passengerEmail,
  });

  final String tripId;
  final List<String> seatIds;
  final String passengerName;
  final String passengerPhone;
  final String? passengerEmail;

  Map<String, dynamic> toJson() {
    final payload = <String, dynamic>{
      'trip_id': tripId.trim(),
      'seat_ids': seatIds.map((id) => id.trim()).toList(growable: false),
      'passenger_name': passengerName.trim(),
      'passenger_phone': passengerPhone.trim(),
    };

    final email = passengerEmail?.trim();

    if (email != null && email.isNotEmpty) {
      payload['passenger_email'] = email;
    }

    return payload;
  }

  void validate() {
    if (tripId.trim().isEmpty) {
      throw const BookingServiceException(
        message: 'Trip ID is required.',
        code: 'INVALID_TRIP_ID',
      );
    }

    if (seatIds.isEmpty) {
      throw const BookingServiceException(
        message: 'Select at least one seat.',
        code: 'NO_SEATS_SELECTED',
      );
    }

    if (seatIds.length > 10) {
      throw const BookingServiceException(
        message: 'You can select a maximum of 10 seats.',
        code: 'SEAT_LIMIT_EXCEEDED',
      );
    }

    final normalizedIds = seatIds
        .map((id) => id.trim())
        .toList(growable: false);

    if (normalizedIds.any((id) => id.isEmpty)) {
      throw const BookingServiceException(
        message: 'One or more selected seat IDs are invalid.',
        code: 'INVALID_SEAT_ID',
      );
    }

    if (normalizedIds.toSet().length != normalizedIds.length) {
      throw const BookingServiceException(
        message: 'Duplicate seat selections are not allowed.',
        code: 'DUPLICATE_SEATS',
      );
    }

    if (passengerName.trim().length < 2) {
      throw const BookingServiceException(
        message: 'Enter a valid passenger name.',
        code: 'INVALID_PASSENGER_NAME',
      );
    }

    if (passengerPhone.trim().length < 7) {
      throw const BookingServiceException(
        message: 'Enter a valid passenger phone number.',
        code: 'INVALID_PASSENGER_PHONE',
      );
    }

    final email = passengerEmail?.trim();

    if (email != null && email.isNotEmpty && !_isValidEmailStatic(email)) {
      throw const BookingServiceException(
        message: 'Enter a valid email address.',
        code: 'INVALID_PASSENGER_EMAIL',
      );
    }
  }

  static bool _isValidEmailStatic(String email) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
  }
}

class BookingRecord {
  const BookingRecord({
    required this.id,
    required this.tripId,
    required this.status,
    required this.totalAmount,
    required this.currency,
    required this.createdAt,
    this.bookingReference,
    this.passengerName,
    this.passengerPhone,
    this.passengerEmail,
    this.seats = const [],
  });

  final String id;
  final String tripId;
  final String status;
  final double totalAmount;
  final String currency;
  final DateTime? createdAt;

  final String? bookingReference;
  final String? passengerName;
  final String? passengerPhone;
  final String? passengerEmail;

  final List<BookingSeat> seats;

  bool get isPendingPayment =>
      status.toLowerCase() == 'pending_payment' ||
      status.toLowerCase() == 'pending';

  bool get isConfirmed => status.toLowerCase() == 'confirmed';
  bool get isCancelled => status.toLowerCase() == 'cancelled';

  factory BookingRecord.fromJson(Map<String, dynamic> json) {
    final rawSeats = json['seats'];
    final seats = <BookingSeat>[];

    if (rawSeats is List) {
      for (final item in rawSeats) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final seatId = _readString(map['trip_seat_id'] ?? map['id']);

          if (seatId.isNotEmpty) {
            seats.add(
              BookingSeat(
                id: seatId,
                tripId: _readString(map['trip_id']),
                seatLabel: _readString(map['seat_label']).toUpperCase(),
                seatStatus: _readString(map['seat_status']).isEmpty
                    ? 'unknown'
                    : _readString(map['seat_status']).toLowerCase(),
                seatFare: _readDouble(map['seat_price']),
                currency: _readString(map['currency']).isEmpty
                    ? 'ETB'
                    : _readString(map['currency']),
              ),
            );
          }
        }
      }
    }

    seats.sort();

    final bookingId = _readString(json['id'] ?? json['booking_id']);
    if (!_isValidUuid(bookingId)) {
      throw FormatException(
        'Server returned a non-UUID booking identifier: "$bookingId".',
      );
    }

    final rawStatus = _readString(json['status'] ?? json['booking_status']);

    return BookingRecord(
      id: bookingId,
      tripId: _readString(json['trip_id']),
      status: rawStatus.isEmpty ? 'pending_payment' : rawStatus,
      totalAmount: _readDouble(
        json['total_amount'] ?? json['total_price'] ?? json['amount'],
      ),
      currency: _readString(json['currency']).isEmpty
          ? 'ETB'
          : _readString(json['currency']),
      createdAt: _readDateTime(json['created_at']),
      bookingReference: _optionalString(
        json['booking_reference'] ?? json['reference'],
      ),
      passengerName: _optionalString(json['passenger_name']),
      passengerPhone: _optionalString(json['passenger_phone']),
      passengerEmail: _optionalString(json['passenger_email']),
      seats: List.unmodifiable(seats),
    );
  }
}

class BookingService {
  BookingService({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  static const String _bookingsEndpoint = 'bookings';
  static const int maximumSeatsPerBooking = 10;

  Future<TripSeatInventory> loadTripSeatInventory(String tripId) async {
    _validateId(tripId, 'Trip ID');

    try {
      final response = await _apiClient.get<dynamic>(
        'trips/${Uri.encodeComponent(tripId)}/seats',
      );

      final data = _extractMap(response);
      final inventory = TripSeatInventory.fromJson(data);

      if (inventory.tripId.isNotEmpty && inventory.tripId != tripId) {
        throw const FormatException(
          'The returned seat inventory belongs to another trip.',
        );
      }

      return inventory;
    } catch (error) {
      throw _mapException(error);
    }
  }

  Future<List<BookingSeat>> loadTripSeats(String tripId) async {
    final inventory = await loadTripSeatInventory(tripId);
    return List.unmodifiable(inventory.seats.where((seat) => seat.isAvailable));
  }

  Future<BookingRecord> createBooking(BookingCreateRequest request) async {
    request.validate();

    try {
      final response = await _apiClient.post<dynamic>(
        _bookingsEndpoint,
        data: request.toJson(),
      );

      final data = _extractMap(response);
      final booking = BookingRecord.fromJson(data);

      if (!_isValidUuid(booking.id)) {
        throw FormatException(
          'The server did not return a valid booking UUID ("${booking.id}").',
        );
      }

      if (booking.tripId.isNotEmpty &&
          booking.tripId != request.tripId.trim()) {
        throw const FormatException(
          'The returned booking belongs to another trip.',
        );
      }

      return booking;
    } catch (error) {
      throw _mapException(error);
    }
  }

  Future<List<BookingRecord>> getMyBookings() async {
    try {
      final response = await _apiClient.get<dynamic>(_bookingsEndpoint);
      final items = _extractList(response);

      final bookings = items
          .map((item) {
            if (item is! Map) {
              throw const FormatException(
                'Invalid booking item returned by the server.',
              );
            }

            return BookingRecord.fromJson(Map<String, dynamic>.from(item));
          })
          .toList(growable: false);

      return List.unmodifiable(bookings);
    } catch (error) {
      throw _mapException(error);
    }
  }

  Future<BookingRecord> getBookingById(String bookingId) async {
    _validateId(bookingId, 'Booking ID');
    _requireUuid(bookingId, 'Booking ID');

    try {
      final response = await _apiClient.get<dynamic>(
        '$_bookingsEndpoint/${Uri.encodeComponent(bookingId.trim())}',
      );

      final booking = BookingRecord.fromJson(_extractMap(response));

      if (!_isValidUuid(booking.id)) {
        throw const FormatException('The server returned an invalid booking.');
      }

      return booking;
    } catch (error) {
      throw _mapException(error);
    }
  }

  Future<BookingRecord> cancelBooking(
    String bookingId, {
    String? reason,
  }) async {
    _validateId(bookingId, 'Booking ID');
    _requireUuid(bookingId, 'Booking ID');

    try {
      final response = await _apiClient.post<dynamic>(
        '$_bookingsEndpoint/${Uri.encodeComponent(bookingId.trim())}/cancel',
        data: reason == null || reason.trim().isEmpty
            ? <String, dynamic>{}
            : <String, dynamic>{'reason': reason.trim()},
      );

      final booking = BookingRecord.fromJson(_extractMap(response));

      if (!_isValidUuid(booking.id)) {
        throw const FormatException('The cancellation response is invalid.');
      }

      return booking;
    } catch (error) {
      throw _mapException(error);
    }
  }

  Future<void> validateSelectedSeats({
    required String tripId,
    required List<String> selectedSeatIds,
  }) async {
    _validateId(tripId, 'Trip ID');

    if (selectedSeatIds.isEmpty) {
      throw const BookingServiceException(
        message: 'Select at least one seat.',
        code: 'NO_SEATS_SELECTED',
      );
    }

    if (selectedSeatIds.length > maximumSeatsPerBooking) {
      throw const BookingServiceException(
        message: 'You can select a maximum of 10 seats.',
        code: 'SEAT_LIMIT_EXCEEDED',
      );
    }

    final uniqueIds = selectedSeatIds.toSet();

    if (uniqueIds.length != selectedSeatIds.length) {
      throw const BookingServiceException(
        message: 'Duplicate seat selections are not allowed.',
        code: 'DUPLICATE_SEATS',
      );
    }

    final inventory = await loadTripSeatInventory(tripId);

    final availableIds = inventory.seats
        .where((seat) => seat.isAvailable)
        .map((seat) => seat.id)
        .toSet();

    final unavailable = uniqueIds.difference(availableIds);

    if (unavailable.isNotEmpty) {
      throw const BookingServiceException(
        message:
            'One or more selected seats are no longer available. '
            'Please refresh the seat map.',
        code: 'SEATS_UNAVAILABLE',
      );
    }
  }

  Map<String, dynamic> _extractMap(dynamic response) {
    dynamic data = response;

    if (data is String) {
      data = jsonDecode(data);
    }

    if (data is Map) {
      final map = Map<String, dynamic>.from(data);

      if (map['data'] is Map) {
        return Map<String, dynamic>.from(map['data'] as Map);
      }

      return map;
    }

    throw const FormatException(
      'The server returned an invalid object response.',
    );
  }

  List<dynamic> _extractList(dynamic response) {
    dynamic data = response;

    if (data is String) {
      data = jsonDecode(data);
    }

    if (data is List) {
      return data;
    }

    if (data is Map) {
      final map = Map<String, dynamic>.from(data);

      if (map['data'] is List) {
        return List<dynamic>.from(map['data'] as List);
      }

      if (map['items'] is List) {
        return List<dynamic>.from(map['items'] as List);
      }

      if (map['results'] is List) {
        return List<dynamic>.from(map['results'] as List);
      }
    }

    throw const FormatException('The server returned an invalid booking list.');
  }

  BookingServiceException _mapException(Object error) {
    if (error is BookingServiceException) {
      return error;
    }

    if (error is ApiException) {
      return BookingServiceException(
        message: _friendlyApiMessage(error),
        statusCode: error.statusCode,
        cause: error,
        code: 'API_ERROR',
      );
    }

    if (error is FormatException) {
      return BookingServiceException(
        message: error.message.isNotEmpty
            ? error.message
            : 'The server returned invalid booking data. Please try again later.',
        code: 'INVALID_SERVER_RESPONSE',
        cause: error,
      );
    }

    return BookingServiceException(
      message:
          'An unexpected booking error occurred. '
          'Please try again.',
      code: 'UNKNOWN_ERROR',
      cause: error,
    );
  }

  String _friendlyApiMessage(ApiException error) {
    if (error.isCancelled) {
      return 'The request was cancelled.';
    }

    if (error.isTimeout) {
      return 'The server took too long to respond. '
          'Check your connection and try again.';
    }

    if (error.isNetworkError) {
      return 'Unable to connect to SmartTrip servers. '
          'Check your internet connection.';
    }

    switch (error.statusCode) {
      case 400:
        return error.message.isNotEmpty
            ? error.message
            : 'The booking request is invalid.';

      case 401:
        return 'Your session has expired. Please sign in again.';

      case 403:
        return 'You are not authorized to perform this action.';

      case 404:
        return 'The requested trip or booking could not be found.';

      case 409:
        return 'The selected seat is no longer available, '
            'or the booking conflicts with existing data.';

      case 422:
        return error.message.isNotEmpty
            ? error.message
            : 'Please check the submitted booking information.';

      case 429:
        return 'Too many requests. Please wait and try again.';

      case 500:
      case 502:
      case 503:
      case 504:
        return 'SmartTrip server is temporarily unavailable. '
            'Please try again later.';

      default:
        return error.message.isNotEmpty
            ? error.message
            : 'A booking request failed.';
    }
  }

  static void _validateId(String value, String fieldName) {
    if (value.trim().isEmpty) {
      throw BookingServiceException(
        message: '$fieldName is required.',
        code: 'INVALID_ID',
      );
    }
  }

  static void _requireUuid(String value, String fieldName) {
    if (!_isValidUuid(value)) {
      throw BookingServiceException(
        message: '$fieldName must be a valid UUID.',
        code: 'INVALID_UUID',
      );
    }
  }
}

String _readString(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

String? _optionalString(dynamic value) {
  final result = _readString(value);
  return result.isEmpty ? null : result;
}

double _readDouble(dynamic value) {
  if (value is num) {
    return value.isFinite ? value.toDouble() : 0;
  }
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return 0;
}

int _readInt(dynamic value, {required int fallback}) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.toInt();
  if (value is String) {
    return int.tryParse(value.trim()) ?? fallback;
  }
  return fallback;
}

DateTime? _readDateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) {
    return DateTime.tryParse(value);
  }
  return null;
}
