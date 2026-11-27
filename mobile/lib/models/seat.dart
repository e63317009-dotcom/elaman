import 'package:flutter/foundation.dart';

/// SmartTrip Ethiopia - Seat domain model.
///
/// Immutable representation of a physical coach seat aligned with
/// SmartTrip Ethiopia backend schemas (`trip_seats` & trip fare APIs).
enum SeatStatus {
  available,
  selected,
  reserved,
  booked,
  blocked,
  locked,
  maintenance,
}

enum SeatType { standard, premium, vip, sleeper, accessible, unknown }

@immutable
class Seat implements Comparable<Seat> {
  const Seat({
    required this.id,
    required this.seatNumber,
    this.tripId,
    this.busId,
    this.row,
    this.column,
    this.floor = 1,
    this.type = SeatType.standard,
    this.status = SeatStatus.available,
    this.price,
    this.baseFare,
    this.extraFare,
    this.currency = 'ETB',
    this.isWindow,
    this.isAisle,
    this.isAccessible = false,
    this.label,
    this.createdAt,
    this.updatedAt,
  });

  static const double defaultVipExtraFare = 50.0;
  static const List<String> coachColumns = ['A', 'B', 'C', 'D'];

  static final RegExp _seatLabelPattern = RegExp(
    r'^\s*(\d+)\s*([A-Za-z]+)\s*$',
  );

  final String id;
  final String seatNumber;
  final String? tripId;
  final String? busId;
  final int? row;
  final int? column;
  final int floor;

  final SeatType type;
  final SeatStatus status;

  /// Explicit final seat price if returned by the backend.
  final double? price;

  /// Trip base fare per seat.
  final double? baseFare;

  /// Additional fare surcharge (e.g., VIP row-1 or seat-specific extra_fare).
  final double? extraFare;

  final String currency;

  final bool? isWindow;
  final bool? isAisle;
  final bool isAccessible;

  final String? label;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  // ---------------------------------------------------------------------------
  // Layout & fare computed properties
  // ---------------------------------------------------------------------------

  String get normalizedSeatLabel => seatNumber.trim().toUpperCase();

  String get displayName {
    final value = label?.trim();
    return (value == null || value.isEmpty) ? normalizedSeatLabel : value;
  }

  /// Parsed 1-based coach row number (e.g., "12A" -> 12).
  int get parsedRowNumber {
    if (row != null && row! > 0) return row!;
    final match = _seatLabelPattern.firstMatch(seatNumber);
    if (match != null) {
      return int.tryParse(match.group(1)!) ?? 9999;
    }
    return 9999;
  }

  /// Parsed column letter in 2+2 coach layout (e.g., "12A" -> "A").
  String get parsedColumnLetter {
    final match = _seatLabelPattern.firstMatch(seatNumber);
    if (match != null) {
      return match.group(2)!.toUpperCase();
    }
    if (column != null && column! >= 0 && column! < coachColumns.length) {
      return coachColumns[column!];
    }
    return normalizedSeatLabel;
  }

  /// 0-based column index for 2+2 coach grid placement (`A=0, B=1, C=2, D=3`).
  int get columnIndex {
    final letter = parsedColumnLetter;
    final idx = coachColumns.indexOf(letter);
    if (idx != -1) return idx;
    if (column != null && column! >= 0) return column!;
    return 99;
  }

  bool get isVipSeat => type == SeatType.vip || parsedRowNumber == 1;

  bool get isWindowSeat {
    if (isWindow != null) return isWindow!;
    final col = columnIndex;
    return col == 0 || col == 3;
  }

  bool get isAisleSeat {
    if (isAisle != null) return isAisle!;
    final col = columnIndex;
    return col == 1 || col == 2;
  }

  /// Effective extra fare applied on top of trip base fare.
  double get effectiveExtraFare {
    if (extraFare != null && extraFare! > 0) return extraFare!;
    if (type == SeatType.vip) return defaultVipExtraFare;
    return extraFare ?? 0.0;
  }

  /// Computes total fare for this seat using optional trip [fallbackBaseFare].
  double effectiveTotalFare({double? fallbackBaseFare}) {
    if (price != null && price! > 0) return price!;
    final resolvedBase = baseFare ?? fallbackBaseFare ?? 0.0;
    return resolvedBase + effectiveExtraFare;
  }

  double get totalFare => effectiveTotalFare();

  bool get isAvailable => status == SeatStatus.available;

  bool get isSelected => status == SeatStatus.selected;

  bool get isReserved => status == SeatStatus.reserved;

  bool get isBooked => status == SeatStatus.booked;

  bool get isBlocked => status == SeatStatus.blocked;

  bool get isLocked => status == SeatStatus.locked;

  bool get isUnderMaintenance => status == SeatStatus.maintenance;

  bool get isSelectable =>
      status == SeatStatus.available || status == SeatStatus.selected;

  // ---------------------------------------------------------------------------
  // Natural coach sorting
  // ---------------------------------------------------------------------------

  @override
  int compareTo(Seat other) {
    final floorCmp = floor.compareTo(other.floor);
    if (floorCmp != 0) return floorCmp;

    final rowCmp = parsedRowNumber.compareTo(other.parsedRowNumber);
    if (rowCmp != 0) return rowCmp;

    final colIdxCmp = columnIndex.compareTo(other.columnIndex);
    if (colIdxCmp != 0) return colIdxCmp;

    final colLetterCmp = parsedColumnLetter.compareTo(other.parsedColumnLetter);
    if (colLetterCmp != 0) return colLetterCmp;

    return normalizedSeatLabel.compareTo(other.normalizedSeatLabel);
  }

  static List<Seat> sortCoachSeats(Iterable<Seat> seats) {
    final list = seats.toList();
    list.sort();
    return list;
  }

  // ---------------------------------------------------------------------------
  // JSON deserialization & serialization
  // ---------------------------------------------------------------------------

  factory Seat.fromJson(
    Map<String, dynamic> json, {
    double? defaultBaseFare,
    String defaultCurrency = 'ETB',
  }) {
    final id = _stringValue(json['id'], field: 'id', required: true)!;

    final seatNumber = _stringValue(
      json['seat_label'] ??
          json['seat_number'] ??
          json['seatNumber'] ??
          json['number'],
      field: 'seat_label',
      required: true,
    )!;

    final row = _intValue(json['row'] ?? json['row_number'], field: 'row');
    final column = _intValue(
      json['column'] ?? json['column_number'],
      field: 'column',
    );
    final floor = _intValue(json['floor'], field: 'floor') ?? 1;

    final price = _doubleValue(json['price'], field: 'price');
    final baseFare =
        _doubleValue(
          json['base_fare'] ?? json['baseFare'],
          field: 'base_fare',
        ) ??
        defaultBaseFare;
    final extraFare = _doubleValue(
      json['extra_fare'] ?? json['extraFare'],
      field: 'extra_fare',
    );

    if (floor < 1 ||
        (row != null && row < 0) ||
        (column != null && column < 0)) {
      throw const FormatException('Invalid seat layout position.');
    }

    for (final value in [price, baseFare, extraFare]) {
      if (value != null && value < 0) {
        throw const FormatException('Seat fare cannot be negative.');
      }
    }

    return Seat(
      id: id,
      seatNumber: seatNumber.toUpperCase(),
      tripId: _optionalString(
        json['trip_id'] ?? json['tripId'],
        field: 'trip_id',
      ),
      busId: _optionalString(json['bus_id'] ?? json['busId'], field: 'bus_id'),
      row: row,
      column: column,
      floor: floor,
      type: _parseSeatType(
        json['seat_class'] ?? json['seat_type'] ?? json['type'],
      ),
      status: _parseSeatStatus(
        json['seat_status'] ?? json['status'] ?? json['seatStatus'],
      ),
      price: price,
      baseFare: baseFare,
      extraFare: extraFare,
      currency:
          _optionalString(
            json['currency'] ?? json['currency_code'],
            field: 'currency',
          ) ??
          defaultCurrency,
      isWindow: _optionalBoolValue(
        json['is_window'] ?? json['isWindow'],
        field: 'is_window',
      ),
      isAisle: _optionalBoolValue(
        json['is_aisle'] ?? json['isAisle'],
        field: 'is_aisle',
      ),
      isAccessible: _boolValue(
        json['is_accessible'] ?? json['isAccessible'],
        field: 'is_accessible',
      ),
      label: _optionalString(
        json['label'] ?? json['display_name'],
        field: 'label',
      ),
      createdAt: _dateValue(
        json['created_at'] ?? json['createdAt'],
        field: 'created_at',
      ),
      updatedAt: _dateValue(
        json['updated_at'] ?? json['updatedAt'],
        field: 'updated_at',
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'trip_id': tripId,
      'bus_id': busId,
      'seat_label': normalizedSeatLabel,
      'seat_status': _statusToJson(status),
      'seat_class': _typeToJson(type),
      'row': row,
      'column': column,
      'floor': floor,
      'price': price,
      'base_fare': baseFare,
      'extra_fare': extraFare,
      'currency': currency,
      'is_window': isWindowSeat,
      'is_aisle': isAisleSeat,
      'is_accessible': isAccessible,
      'label': label,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> toReservationJson() {
    return {'seat_id': id, 'trip_id': tripId};
  }

  // ---------------------------------------------------------------------------
  // Immutable updates
  // ---------------------------------------------------------------------------

  Seat copyWith({
    String? id,
    String? seatNumber,
    String? tripId,
    String? busId,
    int? row,
    int? column,
    int? floor,
    SeatType? type,
    SeatStatus? status,
    double? price,
    double? baseFare,
    double? extraFare,
    String? currency,
    bool? isWindow,
    bool? isAisle,
    bool? isAccessible,
    String? label,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Seat(
      id: id ?? this.id,
      seatNumber: seatNumber ?? this.seatNumber,
      tripId: tripId ?? this.tripId,
      busId: busId ?? this.busId,
      row: row ?? this.row,
      column: column ?? this.column,
      floor: floor ?? this.floor,
      type: type ?? this.type,
      status: status ?? this.status,
      price: price ?? this.price,
      baseFare: baseFare ?? this.baseFare,
      extraFare: extraFare ?? this.extraFare,
      currency: currency ?? this.currency,
      isWindow: isWindow ?? this.isWindow,
      isAisle: isAisle ?? this.isAisle,
      isAccessible: isAccessible ?? this.isAccessible,
      label: label ?? this.label,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Seat select() {
    if (!isAvailable) return this;
    return copyWith(status: SeatStatus.selected);
  }

  Seat deselect() {
    if (!isSelected) return this;
    return copyWith(status: SeatStatus.available);
  }

  // ---------------------------------------------------------------------------
  // Parsing helpers
  // ---------------------------------------------------------------------------

  static String? _stringValue(
    dynamic value, {
    required String field,
    bool required = false,
  }) {
    if (value == null) {
      if (required) {
        throw FormatException('Missing required field: $field.');
      }
      return null;
    }

    if (value is String || value is num) {
      final result = value.toString().trim();
      if (result.isNotEmpty) return result;
    }

    throw FormatException('Invalid string field: $field.');
  }

  static String? _optionalString(dynamic value, {required String field}) {
    if (value == null) return null;
    return _stringValue(value, field: field);
  }

  static int? _intValue(dynamic value, {required String field}) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) {
      if (!value.isFinite || value != value.truncateToDouble()) {
        throw FormatException('Invalid integer: $field.');
      }
      return value.toInt();
    }
    if (value is String) {
      final parsed = int.tryParse(value.trim());
      if (parsed != null) return parsed;
    }
    throw FormatException('Invalid integer: $field.');
  }

  static double? _doubleValue(dynamic value, {required String field}) {
    if (value == null) return null;
    if (value is num) {
      if (!value.isFinite) {
        throw FormatException('Invalid number: $field.');
      }
      return value.toDouble();
    }
    if (value is String) {
      final parsed = double.tryParse(value.trim());
      if (parsed != null && parsed.isFinite) return parsed;
    }
    throw FormatException('Invalid number: $field.');
  }

  static bool? _optionalBoolValue(dynamic value, {required String field}) {
    if (value == null) return null;
    return _boolValue(value, field: field);
  }

  static bool _boolValue(dynamic value, {required String field}) {
    if (value == null) return false;
    if (value is bool) return value;
    if (value == 1 || value == '1' || value == 'true') return true;
    if (value == 0 || value == '0' || value == 'false') return false;
    throw FormatException('Invalid boolean: $field.');
  }

  static DateTime? _dateValue(dynamic value, {required String field}) {
    if (value == null) return null;
    if (value is String) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  static SeatStatus _parseSeatStatus(dynamic value) {
    if (value == null) return SeatStatus.available;
    if (value is! String) {
      throw const FormatException('Invalid seat status.');
    }

    switch (value.trim().toLowerCase()) {
      case 'available':
        return SeatStatus.available;
      case 'selected':
        return SeatStatus.selected;
      case 'reserved':
      case 'held':
        return SeatStatus.reserved;
      case 'booked':
      case 'occupied':
        return SeatStatus.booked;
      case 'blocked':
      case 'unavailable':
        return SeatStatus.blocked;
      case 'locked':
        return SeatStatus.locked;
      case 'maintenance':
      case 'out_of_service':
        return SeatStatus.maintenance;
      default:
        return SeatStatus.blocked;
    }
  }

  static SeatType _parseSeatType(dynamic value) {
    if (value == null) return SeatType.standard;
    if (value is! String) {
      throw const FormatException('Invalid seat type.');
    }

    switch (value.trim().toLowerCase()) {
      case 'standard':
        return SeatType.standard;
      case 'premium':
        return SeatType.premium;
      case 'vip':
        return SeatType.vip;
      case 'sleeper':
        return SeatType.sleeper;
      case 'accessible':
        return SeatType.accessible;
      default:
        return SeatType.unknown;
    }
  }

  static String _statusToJson(SeatStatus status) {
    switch (status) {
      case SeatStatus.available:
        return 'available';
      case SeatStatus.selected:
        return 'selected';
      case SeatStatus.reserved:
        return 'reserved';
      case SeatStatus.booked:
        return 'booked';
      case SeatStatus.blocked:
        return 'blocked';
      case SeatStatus.locked:
        return 'locked';
      case SeatStatus.maintenance:
        return 'maintenance';
    }
  }

  static String _typeToJson(SeatType type) {
    switch (type) {
      case SeatType.standard:
        return 'standard';
      case SeatType.premium:
        return 'premium';
      case SeatType.vip:
        return 'vip';
      case SeatType.sleeper:
        return 'sleeper';
      case SeatType.accessible:
        return 'accessible';
      case SeatType.unknown:
        return 'unknown';
    }
  }

  // ---------------------------------------------------------------------------
  // Equality
  // ---------------------------------------------------------------------------

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Seat &&
            other.id == id &&
            other.seatNumber == seatNumber &&
            other.tripId == tripId &&
            other.busId == busId &&
            other.row == row &&
            other.column == column &&
            other.floor == floor &&
            other.type == type &&
            other.status == status &&
            other.price == price &&
            other.baseFare == baseFare &&
            other.extraFare == extraFare &&
            other.currency == currency &&
            other.isWindow == isWindow &&
            other.isAisle == isAisle &&
            other.isAccessible == isAccessible &&
            other.label == label &&
            other.createdAt == createdAt &&
            other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    seatNumber,
    tripId,
    busId,
    row,
    column,
    floor,
    type,
    status,
    price,
    baseFare,
    extraFare,
    currency,
    isWindow,
    isAisle,
    isAccessible,
    label,
    createdAt,
    updatedAt,
  ]);

  @override
  String toString() {
    return 'Seat('
        'id: $id, '
        'seatNumber: $normalizedSeatLabel, '
        'status: $status, '
        'type: $type, '
        'totalFare: $totalFare $currency'
        ')';
  }
}
