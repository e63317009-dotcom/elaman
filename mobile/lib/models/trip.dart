/// SmartTrip Ethiopia
/// File: lib/models/trip.dart
///
/// Purpose:
/// Represents a transport trip returned by the SmartTrip FastAPI backend,
/// preserving authoritative identifiers for API calls while exposing clean,
/// human-readable route, stop, operator, and vehicle labels for the UI.

library;

class Trip {
  const Trip({
    required this.id,
    required this.routeId,
    required this.vehicleId,
    required this.departureStopId,
    required this.arrivalStopId,
    required this.departureAt,
    required this.fare,
    required this.currency,
    required this.status,
    required this.availableSeats,
    this.driverId,
    this.scheduledArrivalAt,
    this.actualDepartureAt,
    this.actualArrivalAt,
    this.notes,
    this.createdAt,
    this.updatedAt,
    this.originName,
    this.destinationName,
    this.originCity,
    this.destinationCity,
    this.departureStopName,
    this.arrivalStopName,
    this.routeName,
    this.companyName,
    this.operatorName,
    this.vehicleLabel,
    this.vehicleType,
    this.registrationPlate,
    this.estimatedDurationMinutes,
  });

  // ---------------------------------------------------------------------------
  // Identity and relationships (for backend API calls only; never show raw UUIDs)
  // ---------------------------------------------------------------------------

  final String id;
  final String routeId;
  final String vehicleId;
  final String? driverId;
  final String departureStopId;
  final String arrivalStopId;

  // ---------------------------------------------------------------------------
  // Human-readable route, stop, operator, and vehicle metadata
  // ---------------------------------------------------------------------------

  final String? originName;
  final String? destinationName;
  final String? originCity;
  final String? destinationCity;
  final String? departureStopName;
  final String? arrivalStopName;
  final String? routeName;
  final String? companyName;
  final String? operatorName;
  final String? vehicleLabel;
  final String? vehicleType;
  final String? registrationPlate;
  final int? estimatedDurationMinutes;

  // ---------------------------------------------------------------------------
  // Schedule
  // ---------------------------------------------------------------------------

  final DateTime departureAt;
  final DateTime? scheduledArrivalAt;
  final DateTime? actualDepartureAt;
  final DateTime? actualArrivalAt;

  // ---------------------------------------------------------------------------
  // Fare and availability
  // ---------------------------------------------------------------------------

  final double fare;
  final String currency;
  final int availableSeats;

  // ---------------------------------------------------------------------------
  // Operational status and metadata
  // ---------------------------------------------------------------------------

  final String status;
  final String? notes;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  // ---------------------------------------------------------------------------
  // UUID guard & human-readable UI getters
  // ---------------------------------------------------------------------------

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool looksLikeUuid(String? value) {
    if (value == null) return false;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    if (_uuidPattern.hasMatch(trimmed)) return true;
    // Also guard truncated UUIDs like "20000000-0000-4000-800..."
    final hexAndDashCount = trimmed
        .replaceAll(RegExp(r'[0-9a-fA-F-]'), '')
        .length;
    return trimmed.length >= 16 &&
        hexAndDashCount == 0 &&
        trimmed.contains('-');
  }

  static String? _cleanDisplayText(String? raw, {String? fallback}) {
    if (raw == null) return fallback;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || looksLikeUuid(trimmed)) {
      return fallback;
    }
    return trimmed;
  }

  /// Clean origin city or terminal name (never returns a UUID).
  String get displayOrigin {
    return _cleanDisplayText(originCity) ??
        _cleanDisplayText(originName) ??
        _cleanDisplayText(departureStopName) ??
        'Origin';
  }

  /// Clean destination city or terminal name (never returns a UUID).
  String get displayDestination {
    return _cleanDisplayText(destinationCity) ??
        _cleanDisplayText(destinationName) ??
        _cleanDisplayText(arrivalStopName) ??
        'Destination';
  }

  /// Clean "Origin -> Destination" route title.
  String get displayRoute {
    final cleanedRoute = _cleanDisplayText(routeName);
    if (cleanedRoute != null && !cleanedRoute.contains('->')) {
      return cleanedRoute;
    }
    return '$displayOrigin  →  $displayDestination';
  }

  /// Clean transport company / operator name.
  String get displayOperator {
    return _cleanDisplayText(companyName) ??
        _cleanDisplayText(operatorName) ??
        'SmartTrip Partner';
  }

  /// Clean vehicle / bus class description.
  String get displayVehicle {
    final label = _cleanDisplayText(vehicleLabel);
    final type = _cleanDisplayText(vehicleType);
    if (label != null &&
        type != null &&
        label.toLowerCase() != type.toLowerCase()) {
      return '$label · ${type[0].toUpperCase()}${type.substring(1)}';
    }
    return label ??
        (type != null
            ? '${type[0].toUpperCase()}${type.substring(1)}'
            : 'Intercity Coach');
  }

  /// Optional formatted duration string when provided by backend.
  String? get formattedDuration {
    final mins = estimatedDurationMinutes;
    if (mins == null || mins <= 0) return null;
    final hours = mins ~/ 60;
    final rem = mins % 60;
    if (hours > 0 && rem > 0) return '${hours}h ${rem}m';
    if (hours > 0) return '${hours}h';
    return '${rem}m';
  }

  // ---------------------------------------------------------------------------
  // Derived operational properties
  // ---------------------------------------------------------------------------

  bool get hasAvailableSeats => availableSeats > 0;

  bool get isLowSeats => availableSeats > 0 && availableSeats <= 5;

  bool get isScheduled => status.trim().toLowerCase() == 'scheduled';

  bool get hasDeparted =>
      status.trim().toLowerCase() == 'departed' ||
      status.trim().toLowerCase() == 'in_progress' ||
      actualDepartureAt != null;

  bool get hasArrived =>
      status.trim().toLowerCase() == 'arrived' || actualArrivalAt != null;

  bool get isCancelled => status.trim().toLowerCase() == 'cancelled';

  bool get isCompleted =>
      status.trim().toLowerCase() == 'completed' || hasArrived;

  bool get isDemoData {
    final normalizedNotes = (notes ?? '').trim().toLowerCase();
    return normalizedNotes.contains('demo data') ||
        normalizedNotes.contains('not a real departure');
  }

  bool get isPotentiallyBookable =>
      isScheduled && hasAvailableSeats && !isCancelled && !isDemoData;

  bool get hasNotDepartedBySchedule => departureAt.isAfter(DateTime.now());

  DateTime? get effectiveArrivalAt => actualArrivalAt ?? scheduledArrivalAt;

  DateTime get effectiveDepartureAt => actualDepartureAt ?? departureAt;

  // ---------------------------------------------------------------------------
  // JSON deserialization
  // ---------------------------------------------------------------------------

  factory Trip.fromJson(Map<String, dynamic> json) {
    return Trip(
      id: _requiredString(json, 'id'),
      routeId: _requiredString(json, 'route_id'),
      vehicleId: _requiredString(json, 'vehicle_id'),
      driverId: _optionalString(json, 'driver_id'),
      departureStopId: _requiredString(json, 'departure_stop_id'),
      arrivalStopId: _requiredString(json, 'arrival_stop_id'),
      departureAt: _requiredDateTime(json, 'departure_at'),
      scheduledArrivalAt: _optionalDateTime(json, 'scheduled_arrival_at'),
      actualDepartureAt: _optionalDateTime(json, 'actual_departure_at'),
      actualArrivalAt: _optionalDateTime(json, 'actual_arrival_at'),
      fare: _requiredDouble(json, 'fare'),
      currency: _requiredString(json, 'currency'),
      status: _requiredString(json, 'status'),
      availableSeats: _requiredInt(json, 'available_seats'),
      notes: _optionalString(json, 'notes'),
      createdAt: _optionalDateTime(json, 'created_at'),
      updatedAt: _optionalDateTime(json, 'updated_at'),
      originName: _optionalString(json, 'origin_name'),
      destinationName: _optionalString(json, 'destination_name'),
      originCity: _optionalString(json, 'origin_city'),
      destinationCity: _optionalString(json, 'destination_city'),
      departureStopName: _optionalString(json, 'departure_stop_name'),
      arrivalStopName: _optionalString(json, 'arrival_stop_name'),
      routeName: _optionalString(json, 'route_name'),
      companyName: _optionalString(json, 'company_name'),
      operatorName: _optionalString(json, 'operator_name'),
      vehicleLabel:
          _optionalString(json, 'vehicle_label') ??
          _optionalString(json, 'vehicle_name'),
      vehicleType: _optionalString(json, 'vehicle_type'),
      registrationPlate: _optionalString(json, 'registration_plate'),
      estimatedDurationMinutes: _optionalInt(
        json,
        'estimated_duration_minutes',
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'route_id': routeId,
      'vehicle_id': vehicleId,
      'driver_id': driverId,
      'departure_stop_id': departureStopId,
      'arrival_stop_id': arrivalStopId,
      'departure_at': departureAt.toIso8601String(),
      'scheduled_arrival_at': scheduledArrivalAt?.toIso8601String(),
      'actual_departure_at': actualDepartureAt?.toIso8601String(),
      'actual_arrival_at': actualArrivalAt?.toIso8601String(),
      'fare': fare,
      'currency': currency,
      'status': status,
      'available_seats': availableSeats,
      'notes': notes,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'origin_name': originName,
      'destination_name': destinationName,
      'origin_city': originCity,
      'destination_city': destinationCity,
      'departure_stop_name': departureStopName,
      'arrival_stop_name': arrivalStopName,
      'route_name': routeName,
      'company_name': companyName,
      'operator_name': operatorName,
      'vehicle_label': vehicleLabel,
      'vehicle_type': vehicleType,
      'registration_plate': registrationPlate,
      'estimated_duration_minutes': estimatedDurationMinutes,
    };
  }

  // ---------------------------------------------------------------------------
  // JSON validation helpers
  // ---------------------------------------------------------------------------

  static String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    throw FormatException(
      'Trip field "$key" is missing, empty, or not a string.',
    );
  }

  static String? _optionalString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is String) {
      final normalized = value.trim();
      return normalized.isEmpty ? null : normalized;
    }
    throw FormatException('Trip field "$key" must be a string or null.');
  }

  static DateTime _requiredDateTime(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException(
        'Trip field "$key" is missing or is not a valid ISO 8601 string.',
      );
    }
    final parsed = DateTime.tryParse(value.trim());
    if (parsed == null) {
      throw FormatException(
        'Trip field "$key" contains an invalid date/time value.',
      );
    }
    return parsed;
  }

  static DateTime? _optionalDateTime(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! String || value.trim().isEmpty) {
      throw FormatException(
        'Optional trip field "$key" must be an ISO 8601 string or null.',
      );
    }
    final parsed = DateTime.tryParse(value.trim());
    if (parsed == null) {
      throw FormatException(
        'Optional trip field "$key" contains an invalid date/time value.',
      );
    }
    return parsed;
  }

  static double _requiredDouble(Map<String, dynamic> json, String key) {
    final value = json[key];
    final double? parsed;
    if (value is num) {
      parsed = value.toDouble();
    } else if (value is String) {
      parsed = double.tryParse(value.trim());
    } else {
      parsed = null;
    }
    if (parsed == null || !parsed.isFinite || parsed < 0) {
      throw FormatException(
        'Trip field "$key" must be a finite, non-negative number.',
      );
    }
    return parsed;
  }

  static int _requiredInt(Map<String, dynamic> json, String key) {
    final value = json[key];
    final int? parsed;
    if (value is int) {
      parsed = value;
    } else if (value is num) {
      parsed = (!value.isFinite || value % 1 != 0) ? null : value.toInt();
    } else if (value is String) {
      parsed = int.tryParse(value.trim());
    } else {
      parsed = null;
    }
    if (parsed == null || parsed < 0) {
      throw FormatException(
        'Trip field "$key" must be a non-negative integer.',
      );
    }
    return parsed;
  }

  static int? _optionalInt(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is int) return value;
    if (value is num && value.isFinite && value % 1 == 0) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  @override
  String toString() {
    return 'Trip('
        'route: $displayOrigin -> $displayDestination, '
        'operator: $displayOperator, '
        'departureAt: $departureAt, '
        'fare: $fare $currency, '
        'status: $status, '
        'availableSeats: $availableSeats'
        ')';
  }
}
