library;

/// SmartTrip Ethiopia
/// Transport Domain Models
///
/// File:
/// lib/models/transport.dart
/// Purpose:
/// Production-oriented transport domain models for the SmartTrip
/// Ethiopia Flutter mobile application.
///
/// Backend compatibility:
/// FastAPI + Pydantic v2 + SQLAlchemy + PostgreSQL/PostGIS.
///
/// JSON convention:
/// Backend snake_case <-> Dart camelCase.
///
/// Important:
/// IDs are represented as String to support PostgreSQL UUIDs.

typedef JsonMap = Map<String, dynamic>;

/// Shared JSON parsing utilities.
abstract final class TransportJson {
  static String requiredString(
    JsonMap json,
    String key, {
    String? fallbackKey,
  }) {
    final value = json[key] ?? (fallbackKey == null ? null : json[fallbackKey]);

    if (value == null || value.toString().trim().isEmpty) {
      throw FormatException('Missing required field: $key');
    }

    return value.toString().trim();
  }

  static String? nullableString(JsonMap json, String key) {
    final value = json[key];

    if (value == null) return null;

    final result = value.toString().trim();
    return result.isEmpty ? null : result;
  }

  static int? nullableInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();

    return int.tryParse(value.toString());
  }

  static double? nullableDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();

    return double.tryParse(value.toString());
  }

  static bool boolValue(JsonMap json, String key, {bool defaultValue = true}) {
    final value = json[key];

    if (value == null) return defaultValue;
    if (value is bool) return value;

    if (value is num) return value != 0;

    switch (value.toString().toLowerCase().trim()) {
      case 'true':
      case '1':
      case 'yes':
        return true;
      case 'false':
      case '0':
      case 'no':
        return false;
      default:
        return defaultValue;
    }
  }

  static DateTime? nullableDateTime(dynamic value) {
    if (value == null) return null;

    if (value is DateTime) return value;

    return DateTime.tryParse(value.toString());
  }

  static List<String> stringList(dynamic value) {
    if (value == null) return const [];

    if (value is List) {
      return value
          .where((item) => item != null)
          .map((item) => item.toString())
          .toList(growable: false);
    }

    return const [];
  }

  static JsonMap nestedMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;

    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }

    return <String, dynamic>{};
  }
}

/// ---------------------------------------------------------------------------
/// TRANSPORT COMPANY
/// ---------------------------------------------------------------------------

class TransportCompany {
  final String id;
  final String companyName;

  final String? registrationNumber;
  final String? contactPhone;
  final String? contactEmail;
  final String? address;
  final String? logoUrl;
  final String? description;

  final bool isVerified;
  final bool isActive;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  const TransportCompany({
    required this.id,
    required this.companyName,
    this.registrationNumber,
    this.contactPhone,
    this.contactEmail,
    this.address,
    this.logoUrl,
    this.description,
    this.isVerified = false,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  factory TransportCompany.fromJson(JsonMap json) {
    return TransportCompany(
      id: TransportJson.requiredString(json, 'id'),
      companyName: TransportJson.requiredString(json, 'company_name'),
      registrationNumber: TransportJson.nullableString(
        json,
        'registration_number',
      ),
      contactPhone: TransportJson.nullableString(json, 'contact_phone'),
      contactEmail: TransportJson.nullableString(json, 'contact_email'),
      address: TransportJson.nullableString(json, 'address'),
      logoUrl: TransportJson.nullableString(json, 'logo_url'),
      description: TransportJson.nullableString(json, 'description'),
      isVerified: TransportJson.boolValue(
        json,
        'is_verified',
        defaultValue: false,
      ),
      isActive: TransportJson.boolValue(json, 'is_active'),
      createdAt: TransportJson.nullableDateTime(json['created_at']),
      updatedAt: TransportJson.nullableDateTime(json['updated_at']),
    );
  }

  JsonMap toJson() {
    return {
      'id': id,
      'company_name': companyName,
      'registration_number': registrationNumber,
      'contact_phone': contactPhone,
      'contact_email': contactEmail,
      'address': address,
      'logo_url': logoUrl,
      'description': description,
      'is_verified': isVerified,
      'is_active': isActive,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  TransportCompany copyWith({
    String? companyName,
    String? registrationNumber,
    String? contactPhone,
    String? contactEmail,
    String? address,
    String? logoUrl,
    String? description,
    bool? isVerified,
    bool? isActive,
    DateTime? updatedAt,
  }) {
    return TransportCompany(
      id: id,
      companyName: companyName ?? this.companyName,
      registrationNumber: registrationNumber ?? this.registrationNumber,
      contactPhone: contactPhone ?? this.contactPhone,
      contactEmail: contactEmail ?? this.contactEmail,
      address: address ?? this.address,
      logoUrl: logoUrl ?? this.logoUrl,
      description: description ?? this.description,
      isVerified: isVerified ?? this.isVerified,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  String toString() => 'TransportCompany($companyName, $id)';
}

/// ---------------------------------------------------------------------------
/// VEHICLE
/// ---------------------------------------------------------------------------

class Vehicle {
  final String id;
  final String companyId;

  final String registrationPlate;
  final String? fleetNumber;

  final String? make;
  final String? model;

  final int? manufactureYear;

  final String vehicleType;
  final int seatCapacity;

  final String status;

  final List<String> amenities;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Vehicle({
    required this.id,
    required this.companyId,
    required this.registrationPlate,
    this.fleetNumber,
    this.make,
    this.model,
    this.manufactureYear,
    required this.vehicleType,
    required this.seatCapacity,
    this.status = 'active',
    this.amenities = const [],
    this.createdAt,
    this.updatedAt,
  });

  bool get isActive => status.toLowerCase() == 'active';

  bool get isUnderMaintenance => status.toLowerCase() == 'maintenance';

  bool get isAvailable => isActive && seatCapacity > 0;

  factory Vehicle.fromJson(JsonMap json) {
    return Vehicle(
      id: TransportJson.requiredString(json, 'id'),
      companyId: TransportJson.requiredString(json, 'company_id'),
      registrationPlate: TransportJson.requiredString(
        json,
        'registration_plate',
      ),
      fleetNumber: TransportJson.nullableString(json, 'fleet_number'),
      make: TransportJson.nullableString(json, 'make'),
      model: TransportJson.nullableString(json, 'model'),
      manufactureYear: TransportJson.nullableInt(json['manufacture_year']),
      vehicleType: TransportJson.requiredString(json, 'vehicle_type'),
      seatCapacity: TransportJson.nullableInt(json['seat_capacity']) ?? 0,
      status: TransportJson.nullableString(json, 'status') ?? 'active',
      amenities: TransportJson.stringList(json['amenities']),
      createdAt: TransportJson.nullableDateTime(json['created_at']),
      updatedAt: TransportJson.nullableDateTime(json['updated_at']),
    );
  }

  JsonMap toJson() {
    return {
      'id': id,
      'company_id': companyId,
      'registration_plate': registrationPlate,
      'fleet_number': fleetNumber,
      'make': make,
      'model': model,
      'manufacture_year': manufactureYear,
      'vehicle_type': vehicleType,
      'seat_capacity': seatCapacity,
      'status': status,
      'amenities': amenities,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  Vehicle copyWith({
    String? registrationPlate,
    String? fleetNumber,
    String? make,
    String? model,
    int? manufactureYear,
    String? vehicleType,
    int? seatCapacity,
    String? status,
    List<String>? amenities,
    DateTime? updatedAt,
  }) {
    return Vehicle(
      id: id,
      companyId: companyId,
      registrationPlate: registrationPlate ?? this.registrationPlate,
      fleetNumber: fleetNumber ?? this.fleetNumber,
      make: make ?? this.make,
      model: model ?? this.model,
      manufactureYear: manufactureYear ?? this.manufactureYear,
      vehicleType: vehicleType ?? this.vehicleType,
      seatCapacity: seatCapacity ?? this.seatCapacity,
      status: status ?? this.status,
      amenities: amenities ?? this.amenities,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  String toString() => 'Vehicle($registrationPlate, $id)';
}

/// ---------------------------------------------------------------------------
/// STOP
/// ---------------------------------------------------------------------------

class Stop {
  final String id;
  final String stopName;

  final String? city;
  final String? region;
  final String? address;

  final double? latitude;
  final double? longitude;

  final bool isActive;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Stop({
    required this.id,
    required this.stopName,
    this.city,
    this.region,
    this.address,
    this.latitude,
    this.longitude,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  bool get hasCoordinates => latitude != null && longitude != null;

  bool get hasValidCoordinates =>
      hasCoordinates &&
      latitude! >= -90 &&
      latitude! <= 90 &&
      longitude! >= -180 &&
      longitude! <= 180;

  String get displayLocation {
    final parts = [
      stopName,
      city,
      region,
    ].where((part) => part != null && part.isNotEmpty);

    return parts.join(', ');
  }

  factory Stop.fromJson(JsonMap json) {
    return Stop(
      id: TransportJson.requiredString(json, 'id'),
      stopName: TransportJson.requiredString(json, 'stop_name'),
      city: TransportJson.nullableString(json, 'city'),
      region: TransportJson.nullableString(json, 'region'),
      address: TransportJson.nullableString(json, 'address'),
      latitude: TransportJson.nullableDouble(json['latitude']),
      longitude: TransportJson.nullableDouble(json['longitude']),
      isActive: TransportJson.boolValue(json, 'is_active'),
      createdAt: TransportJson.nullableDateTime(json['created_at']),
      updatedAt: TransportJson.nullableDateTime(json['updated_at']),
    );
  }

  JsonMap toJson() {
    return {
      'id': id,
      'stop_name': stopName,
      'city': city,
      'region': region,
      'address': address,
      'latitude': latitude,
      'longitude': longitude,
      'is_active': isActive,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  Stop copyWith({
    String? stopName,
    String? city,
    String? region,
    String? address,
    double? latitude,
    double? longitude,
    bool? isActive,
    DateTime? updatedAt,
  }) {
    return Stop(
      id: id,
      stopName: stopName ?? this.stopName,
      city: city ?? this.city,
      region: region ?? this.region,
      address: address ?? this.address,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  String toString() => 'Stop($stopName, $id)';
}

/// ---------------------------------------------------------------------------
/// ROUTE STOP
/// ---------------------------------------------------------------------------

class RouteStop {
  final String id;
  final String routeId;
  final String stopId;

  final int stopOrder;

  final double? distanceFromOriginKm;

  final int? arrivalOffsetMinutes;
  final int? departureOffsetMinutes;

  /// Optional expanded stop information returned by the API.
  final Stop? stop;

  const RouteStop({
    required this.id,
    required this.routeId,
    required this.stopId,
    required this.stopOrder,
    this.distanceFromOriginKm,
    this.arrivalOffsetMinutes,
    this.departureOffsetMinutes,
    this.stop,
  });

  factory RouteStop.fromJson(JsonMap json) {
    final stopJson = TransportJson.nestedMap(json['stop']);

    return RouteStop(
      id: TransportJson.requiredString(json, 'id'),
      routeId: TransportJson.requiredString(json, 'route_id'),
      stopId: TransportJson.requiredString(json, 'stop_id'),
      stopOrder: TransportJson.nullableInt(json['stop_order']) ?? 0,
      distanceFromOriginKm: TransportJson.nullableDouble(
        json['distance_from_origin_km'],
      ),
      arrivalOffsetMinutes: TransportJson.nullableInt(
        json['arrival_offset_minutes'],
      ),
      departureOffsetMinutes: TransportJson.nullableInt(
        json['departure_offset_minutes'],
      ),
      stop: stopJson.isEmpty ? null : Stop.fromJson(stopJson),
    );
  }

  JsonMap toJson({bool includeStop = true}) {
    return {
      'id': id,
      'route_id': routeId,
      'stop_id': stopId,
      'stop_order': stopOrder,
      'distance_from_origin_km': distanceFromOriginKm,
      'arrival_offset_minutes': arrivalOffsetMinutes,
      'departure_offset_minutes': departureOffsetMinutes,
      if (includeStop && stop != null) 'stop': stop!.toJson(),
    };
  }

  RouteStop copyWith({
    int? stopOrder,
    double? distanceFromOriginKm,
    int? arrivalOffsetMinutes,
    int? departureOffsetMinutes,
    Stop? stop,
  }) {
    return RouteStop(
      id: id,
      routeId: routeId,
      stopId: stopId,
      stopOrder: stopOrder ?? this.stopOrder,
      distanceFromOriginKm: distanceFromOriginKm ?? this.distanceFromOriginKm,
      arrivalOffsetMinutes: arrivalOffsetMinutes ?? this.arrivalOffsetMinutes,
      departureOffsetMinutes:
          departureOffsetMinutes ?? this.departureOffsetMinutes,
      stop: stop ?? this.stop,
    );
  }

  @override
  String toString() => 'RouteStop($stopId, order: $stopOrder)';
}

/// ---------------------------------------------------------------------------
/// ROUTE
/// ---------------------------------------------------------------------------

class Route {
  final String id;
  final String companyId;

  final String routeName;

  final String originStopId;
  final String destinationStopId;

  final double? distanceKm;

  final int? estimatedDurationMinutes;

  final String? description;

  final bool isActive;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Optional expanded relationships.
  final Stop? originStop;
  final Stop? destinationStop;

  final List<RouteStop> routeStops;

  const Route({
    required this.id,
    required this.companyId,
    required this.routeName,
    required this.originStopId,
    required this.destinationStopId,
    this.distanceKm,
    this.estimatedDurationMinutes,
    this.description,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
    this.originStop,
    this.destinationStop,
    this.routeStops = const [],
  });

  bool get hasValidEndpoints => originStopId != destinationStopId;

  bool get hasIntermediateStops => routeStops.isNotEmpty;

  List<RouteStop> get orderedStops {
    final result = List<RouteStop>.of(routeStops);

    result.sort((a, b) => a.stopOrder.compareTo(b.stopOrder));

    return List.unmodifiable(result);
  }

  factory Route.fromJson(JsonMap json) {
    final originJson = TransportJson.nestedMap(json['origin_stop']);

    final destinationJson = TransportJson.nestedMap(json['destination_stop']);

    final rawStops = json['route_stops'];

    final routeStops = rawStops is List
        ? rawStops
              .whereType<Map>()
              .map((item) => RouteStop.fromJson(TransportJson.nestedMap(item)))
              .toList()
        : <RouteStop>[];

    return Route(
      id: TransportJson.requiredString(json, 'id'),
      companyId: TransportJson.requiredString(json, 'company_id'),
      routeName: TransportJson.requiredString(json, 'route_name'),
      originStopId: TransportJson.requiredString(json, 'origin_stop_id'),
      destinationStopId: TransportJson.requiredString(
        json,
        'destination_stop_id',
      ),
      distanceKm: TransportJson.nullableDouble(json['distance_km']),
      estimatedDurationMinutes: TransportJson.nullableInt(
        json['estimated_duration_minutes'],
      ),
      description: TransportJson.nullableString(json, 'description'),
      isActive: TransportJson.boolValue(json, 'is_active'),
      createdAt: TransportJson.nullableDateTime(json['created_at']),
      updatedAt: TransportJson.nullableDateTime(json['updated_at']),
      originStop: originJson.isEmpty ? null : Stop.fromJson(originJson),
      destinationStop: destinationJson.isEmpty
          ? null
          : Stop.fromJson(destinationJson),
      routeStops: routeStops,
    );
  }

  JsonMap toJson({bool includeRelationships = true}) {
    return {
      'id': id,
      'company_id': companyId,
      'route_name': routeName,
      'origin_stop_id': originStopId,
      'destination_stop_id': destinationStopId,
      'distance_km': distanceKm,
      'estimated_duration_minutes': estimatedDurationMinutes,
      'description': description,
      'is_active': isActive,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      if (includeRelationships) ...{
        if (originStop != null) 'origin_stop': originStop!.toJson(),
        if (destinationStop != null)
          'destination_stop': destinationStop!.toJson(),
        'route_stops': routeStops.map((item) => item.toJson()).toList(),
      },
    };
  }

  Route copyWith({
    String? routeName,
    String? originStopId,
    String? destinationStopId,
    double? distanceKm,
    int? estimatedDurationMinutes,
    String? description,
    bool? isActive,
    DateTime? updatedAt,
    Stop? originStop,
    Stop? destinationStop,
    List<RouteStop>? routeStops,
  }) {
    return Route(
      id: id,
      companyId: companyId,
      routeName: routeName ?? this.routeName,
      originStopId: originStopId ?? this.originStopId,
      destinationStopId: destinationStopId ?? this.destinationStopId,
      distanceKm: distanceKm ?? this.distanceKm,
      estimatedDurationMinutes:
          estimatedDurationMinutes ?? this.estimatedDurationMinutes,
      description: description ?? this.description,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      originStop: originStop ?? this.originStop,
      destinationStop: destinationStop ?? this.destinationStop,
      routeStops: routeStops ?? this.routeStops,
    );
  }

  @override
  String toString() => 'Route($routeName, $id)';
}

/// ---------------------------------------------------------------------------
/// ROUTE DETAILS
/// ---------------------------------------------------------------------------

/// Expanded route information.
///
/// Useful for:
/// - Route details screens.
/// - Trip search results.
/// - Intermediate stop displays.
/// - Journey planning.

class RouteDetails {
  final Route route;

  final Stop originStop;
  final Stop destinationStop;

  final List<RouteStop> intermediateStops;

  const RouteDetails({
    required this.route,
    required this.originStop,
    required this.destinationStop,
    this.intermediateStops = const [],
  });

  List<RouteStop> get orderedIntermediateStops {
    final result = List<RouteStop>.of(intermediateStops);

    result.sort((a, b) => a.stopOrder.compareTo(b.stopOrder));

    return List.unmodifiable(result);
  }

  factory RouteDetails.fromJson(JsonMap json) {
    final routeJson = TransportJson.nestedMap(json['route'] ?? json);

    final originJson = TransportJson.nestedMap(
      json['origin_stop'] ?? routeJson['origin_stop'],
    );

    final destinationJson = TransportJson.nestedMap(
      json['destination_stop'] ?? routeJson['destination_stop'],
    );

    if (originJson.isEmpty || destinationJson.isEmpty) {
      throw const FormatException(
        'RouteDetails requires origin_stop and destination_stop.',
      );
    }

    final route = Route.fromJson({
      ...routeJson,
      'origin_stop': originJson,
      'destination_stop': destinationJson,
    });

    final rawStops = json['intermediate_stops'] ?? routeJson['route_stops'];

    final stops = rawStops is List
        ? rawStops
              .whereType<Map>()
              .map((item) => RouteStop.fromJson(TransportJson.nestedMap(item)))
              .toList()
        : <RouteStop>[];

    return RouteDetails(
      route: route,
      originStop: Stop.fromJson(originJson),
      destinationStop: Stop.fromJson(destinationJson),
      intermediateStops: stops,
    );
  }

  JsonMap toJson() {
    return {
      'route': route.toJson(includeRelationships: false),
      'origin_stop': originStop.toJson(),
      'destination_stop': destinationStop.toJson(),
      'intermediate_stops': intermediateStops
          .map((item) => item.toJson())
          .toList(),
    };
  }
}
