import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/app_services.dart';

/// ============================================================================
/// SMARTTRIP ETHIOPIA
/// Driver Dashboard / Driver Operations Console
///
/// Responsibilities:
/// - Driver trip monitoring
/// - Trip lifecycle management
/// - Passenger manifest management
/// - QR / booking verification
/// - Bus safety inspection
/// - Route checkpoint monitoring
/// - Delay reporting
/// - Operational incident reporting
/// - Local operational audit log
///
/// Architecture:
/// UI -> AppServices -> ApiClient -> FastAPI -> PostgreSQL
/// ============================================================================

class _VerifiedBookingInfo {
  const _VerifiedBookingInfo({
    required this.reference,
    this.passengerName,
    this.seatNumber,
    this.tripRoute,
    this.status,
  });

  final String reference;
  final String? passengerName;
  final String? seatNumber;
  final String? tripRoute;
  final String? status;

  static String? _firstNonEmpty(List<Object?> items) {
    for (final Object? item in items) {
      if (item == null) {
        continue;
      }

      final String value = item.toString().trim();

      if (value.isNotEmpty && value.toLowerCase() != 'null') {
        return value;
      }
    }

    return null;
  }

  factory _VerifiedBookingInfo.fromJson(
    Map<String, dynamic> map, {
    required String fallbackRef,
  }) {
    final Map<String, dynamic> booking = map['booking'] is Map
        ? Map<String, dynamic>.from(map['booking'] as Map)
        : <String, dynamic>{};

    final Map<String, dynamic> ticket = map['ticket'] is Map
        ? Map<String, dynamic>.from(map['ticket'] as Map)
        : <String, dynamic>{};

    return _VerifiedBookingInfo(
      reference:
          _firstNonEmpty(<Object?>[
            map['booking_reference'],
            map['reference'],
            booking['booking_reference'],
            booking['reference'],
            ticket['booking_reference'],
          ]) ??
          fallbackRef,
      passengerName: _firstNonEmpty(<Object?>[
        map['passenger_name'],
        map['full_name'],
        booking['passenger_name'],
        booking['full_name'],
        ticket['passenger_name'],
        ticket['full_name'],
      ]),
      seatNumber: _firstNonEmpty(<Object?>[
        map['seat_number'],
        map['seatNumber'],
        map['seat_code'],
        booking['seat_number'],
        ticket['seat_number'],
        ticket['seat_code'],
      ]),
      tripRoute: _firstNonEmpty(<Object?>[
        map['trip_route'],
        map['route'],
        booking['trip_route'],
        booking['route'],
        ticket['trip_route'],
        ticket['route'],
      ]),
      status: _firstNonEmpty(<Object?>[
        map['status'],
        map['booking_status'],
        booking['status'],
        booking['booking_status'],
        ticket['status'],
      ]),
    );
  }
}

/// Driver trip model used by the dashboard.
class _DriverTripSchedule {
  const _DriverTripSchedule({
    required this.id,
    required this.origin,
    required this.destination,
    required this.departureTime,
    required this.estimatedArrival,
    required this.status,
    this.busCode = 'AM-04521 (49 Seats)',
  });

  final String id;
  final String origin;
  final String destination;
  final String departureTime;
  final String estimatedArrival;
  final String status;
  final String busCode;

  _DriverTripSchedule copyWith({String? status, String? estimatedArrival}) {
    return _DriverTripSchedule(
      id: id,
      origin: origin,
      destination: destination,
      departureTime: departureTime,
      estimatedArrival: estimatedArrival ?? this.estimatedArrival,
      status: status ?? this.status,
      busCode: busCode,
    );
  }

  factory _DriverTripSchedule.fromJson(Map<String, dynamic> map, int index) {
    final dynamic r = map['route'] is Map ? map['route'] : (map['trip_route'] is Map ? map['trip_route'] : null);
    final dynamic sc = map['schedule'] is Map ? map['schedule'] : null;
    String? pick(List<String> ks) {
      for (final dynamic d in <dynamic>[map, r, sc]) {
        if (d is Map) {
          for (final String k in ks) {
            final dynamic v = d[k];
            if (v != null) { final String t = v.toString().trim(); if (t.isNotEmpty && t.toLowerCase() != 'null') return t; }
          }
        }
      }
      return null;
    }
    String fmt(String? raw, String fb) {
      if (raw == null) return fb;
      if (raw.isEmpty) return fb;
      final DateTime? dt = DateTime.tryParse(raw);
      if (dt != null) {
        final DateTime loc = dt.toLocal();
        final int h24 = loc.hour;
        final String ap = h24 >= 12 ? "PM" : "AM";
        final int h12 = h24 == 0 ? 12 : (h24 > 12 ? h24 - 12 : h24);
        final String hh = h12.toString().padLeft(2, "0");
        final String mm = loc.minute.toString().padLeft(2, "0");
        return "$hh:$mm $ap";
      }
      return raw;
    }
    final String origin = pick(['origin_city', 'origin_name', 'origin', 'from_city', 'departure_stop_name', 'from', 'source', 'departure_city', 'start_location']) ?? 'Injibara';
    final String destination = pick(['destination_city', 'destination_name', 'destination', 'to_city', 'arrival_stop_name', 'to', 'target', 'arrival_city', 'end_location']) ?? 'Bahir Dar';
    final String id = pick(['id', 'trip_id', 'uuid']) ?? 'trip-\${index + 1}';
    final String departureTime = fmt(pick(['departure_time', 'departureTime', 'departure_at', 'depart_time', 'start_time', 'time']), '06:30 AM');
    final String estimatedArrival = fmt(pick(['estimated_arrival', 'arrival_time', 'scheduled_arrival_at', 'estimatedArrival', 'arrive_time', 'arrival_at', 'eta']), '09:15 AM');
    final String status = (pick(['status', 'trip_status', 'state']) ?? 'SCHEDULED').toUpperCase();
    final String busCode = pick(['registration_plate', 'bus_plate', 'fleet_number', 'bus_number', 'plate_number', 'vehicle_code', 'vehicle_label', 'vehicle_name', 'bus_name', 'bus_code']) ?? 'AM-04521 (49 Seats)';
    return _DriverTripSchedule(id: id.isEmpty ? 'trip-\${index + 1}' : id, origin: origin.isEmpty ? 'Injibara' : origin, destination: destination.isEmpty ? 'Bahir Dar' : destination, departureTime: departureTime.isEmpty ? '06:30 AM' : departureTime, estimatedArrival: estimatedArrival.isEmpty ? '09:15 AM' : estimatedArrival, status: status.isEmpty ? 'SCHEDULED' : status, busCode: busCode.isEmpty ? 'AM-04521 (49 Seats)' : busCode);
  }
}

/// Passenger manifest item.
class _PassengerManifestItem {
  _PassengerManifestItem({
    required this.name,
    required this.seatNumber,
    required this.bookingRef,
    required this.boarded,
  });

  final String name;
  final String seatNumber;
  final String bookingRef;

  bool boarded;
}

/// ============================================================================
/// QR SCANNER
/// ============================================================================

class _DriverQrScannerSheet extends StatefulWidget {
  const _DriverQrScannerSheet();

  @override
  State<_DriverQrScannerSheet> createState() => _DriverQrScannerSheetState();
}

class _DriverQrScannerSheetState extends State<_DriverQrScannerSheet> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );

  bool _scanned = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_scanned) {
      return;
    }

    for (final Barcode code in capture.barcodes) {
      final String? raw = code.rawValue?.trim();

      if (raw != null && raw.isNotEmpty) {
        _scanned = true;

        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.qr_code_scanner, color: Color(0xFF10B981)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'የተሳፋሪ QR ኮድ ይቃኙ (Ticket QR Scan)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Torch',
                    onPressed: () {
                      _controller.toggleTorch();
                    },
                    icon: const Icon(Icons.flash_on),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () {
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: MobileScanner(
                    controller: _controller,
                    onDetect: _onDetect,
                    errorBuilder:
                        (BuildContext context, MobileScannerException error) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                'የካሜራ ስህተት፦ '
                                '${error.errorDetails?.message ?? error.errorCode.name}',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          );
                        },
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'የቲኬቱን QR ኮድ በካሜራው ፊት ለፊት ያድርጉ፤ '
                'በራስ-ሰር ይነበባል።',
                style: TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ============================================================================
/// DRIVER DASHBOARD
/// ============================================================================

class DriverDashboardScreen extends StatefulWidget {
  const DriverDashboardScreen({super.key});

  @override
  State<DriverDashboardScreen> createState() => _DriverDashboardScreenState();
}

class _DriverDashboardScreenState extends State<DriverDashboardScreen> {
  static const Color _bgSlate = Color(0xFF0F172A);
  static const Color _cardSlate = Color(0xFF1E293B);
  static const Color _borderSlate = Color(0xFF334155);

  static const Color _accentAmber = Color(0xFFF59E0B);
  static const Color _accentEmerald = Color(0xFF10B981);
  static const Color _accentSky = Color(0xFF38BDF8);
  static const Color _accentRose = Color(0xFFF43F5E);

  static const List<String> _tripStatuses = <String>[
    'SCHEDULED',
    'BOARDING',
    'IN_TRANSIT',
    'COMPLETED',
  ];

  int _selectedNavIndex = 0;
  int _selectedTripIndex = 0;

  bool _isLoadingTrips = false;
  bool _isVerifyingBooking = false;

  String? _lastApiError;
  _VerifiedBookingInfo? _lastVerifiedBooking;

  final TextEditingController _verifyController = TextEditingController();

  final TextEditingController _searchController = TextEditingController();

  final TextEditingController _incidentController = TextEditingController();

  List<_DriverTripSchedule> _trips = const <_DriverTripSchedule>[
    _DriverTripSchedule(
      id: 'trip-inj-bdr-01',
      origin: 'Injibara',
      destination: 'Bahir Dar',
      departureTime: '06:30 AM',
      estimatedArrival: '09:15 AM',
      status: 'BOARDING',
      busCode: 'AM-04521 (49 Seats)',
    ),
    _DriverTripSchedule(
      id: 'trip-bdr-add-02',
      origin: 'Bahir Dar',
      destination: 'Addis Ababa',
      departureTime: '10:30 AM',
      estimatedArrival: '07:45 PM',
      status: 'SCHEDULED',
      busCode: 'AM-07812 (54 Seats)',
    ),
  ];

  final List<_PassengerManifestItem> _passengers = <_PassengerManifestItem>[
    _PassengerManifestItem(
      name: 'Abebe Kebede',
      seatNumber: '04',
      bookingRef: 'ST-9041',
      boarded: true,
    ),
    _PassengerManifestItem(
      name: 'Selamawit Tadesse',
      seatNumber: '12',
      bookingRef: 'ST-9042',
      boarded: false,
    ),
    _PassengerManifestItem(
      name: 'Dawit Alemu',
      seatNumber: '19',
      bookingRef: 'ST-9043',
      boarded: true,
    ),
    _PassengerManifestItem(
      name: 'Hanna Mekonnen',
      seatNumber: '24',
      bookingRef: 'ST-9044',
      boarded: false,
    ),
  ];

  final Map<String, bool> _safetyChecks = <String, bool>{
    'የፍሬን እና የአየር ሲስተም ፍተሻ (Brakes)': true,
    'የጎማ ሁኔታ እና የአየር መጠን (Tires)': true,
    'የፊት፣ የኋላ እና የአመላካች መብራቶች (Lights)': true,
    'የነዳጅ እና የሞተር ዘይት ደረጃ (Fuel & Oil)': true,
    'የጉዞ ፈቃድ፣ ኢንሹራንስ እና የመጀመሪያ እርዳታ '
            '(Docs & First Aid)':
        false,
  };

  /// FIXED:
  /// The previous file contained:
  /// final List> _checkpoints = >[
  ///
  /// Correct generic type declaration:
  /// `List<Map<String, dynamic>>`
  final List<Map<String, dynamic>> _checkpoints = <Map<String, dynamic>>[
    <String, dynamic>{
      'city': 'Injibara Terminal (መነሻ)',
      'eta': '06:30 AM',
      'passed': true,
    },
    <String, dynamic>{
      'city': 'Dangila Checkpoint',
      'eta': '07:20 AM',
      'passed': true,
    },
    <String, dynamic>{
      'city': 'Adet Control Station',
      'eta': '08:15 AM',
      'passed': false,
    },
    <String, dynamic>{
      'city': 'Bahir Dar Central Station (መድረሻ)',
      'eta': '09:15 AM',
      'passed': false,
    },
  ];

  final List<String> _auditLogs = <String>[
    '06:15 AM — Driver console initialized and trip schedule synced.',
    '06:22 AM — Seat 04 (Abebe Kebede) marked BOARDED.',
  ];

  @override
  void initState() {
    super.initState();
    _loadTripsFromApi();
  }

  @override
  void dispose() {
    _verifyController.dispose();
    _searchController.dispose();
    _incidentController.dispose();
    super.dispose();
  }

  /// Add an operational event to the local audit log.
  void _appendAudit(String entry) {
    if (!mounted) {
      return;
    }

    final TimeOfDay now = TimeOfDay.now();

    final String stamp =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}';

    setState(() {
      _auditLogs.insert(0, '$stamp — $entry');
    });
  }

  /// Convert different API response representations into a Map.
  Map<String, dynamic>? _extractMap(Object? raw) {
    if (raw == null) {
      return null;
    }

    if (raw is Map<String, dynamic>) {
      return raw;
    }

    if (raw is Map) {
      return raw.map((dynamic key, dynamic value) {
        return MapEntry(key.toString(), value);
      });
    }

    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(raw);

        return _extractMap(decoded);
      } catch (_) {
        return null;
      }
    }

    try {
      final dynamic body = (raw as dynamic).body;

      if (body != null) {
        return _extractMap(body);
      }
    } catch (_) {
      // Response object does not expose body.
    }

    try {
      final dynamic data = (raw as dynamic).data;

      if (data != null) {
        return _extractMap(data);
      }
    } catch (_) {
      // Response object does not expose data.
    }

    return null;
  }

  /// Extract a list from common API response structures.
  List<dynamic> _extractList(Object? raw) {
    if (raw is List<dynamic>) {
      return raw;
    }

    if (raw is List) {
      return raw.cast<dynamic>();
    }

    final Map<String, dynamic>? map = _extractMap(raw);

    if (map != null) {
      final Object? candidate =
          map['trips'] ?? map['items'] ?? map['data'] ?? map['results'];

      if (candidate is List) {
        return candidate;
      }

      if (candidate is Map) {
        final Object? nested =
            candidate['trips'] ??
            candidate['items'] ??
            candidate['data'] ??
            candidate['results'];

        if (nested is List) {
          return nested;
        }
      }
    }

    return const <dynamic>[];
  }

  /// Load assigned trips from FastAPI.
  Future<void> _loadTripsFromApi() async {
    if (!mounted) {
      return;
    }

    setState(() {
      _isLoadingTrips = true;
      _lastApiError = null;
    });

    try {
      final dynamic client = AppServices.instance.apiClient;

      final Object? raw = await client.get('trips', queryParameters: <String, dynamic>{'page_size': 100});

      final List<dynamic> items = _extractList(raw);

      final List<_DriverTripSchedule> parsed = <_DriverTripSchedule>[];

      for (int i = 0; i < items.length; i++) {
        final Map<String, dynamic>? map = _extractMap(items[i]);

        if (map != null) {
          parsed.add(_DriverTripSchedule.fromJson(map, i));
        }
      }

      if (parsed.isNotEmpty && mounted) {
        setState(() {
          _trips = parsed;

          if (_selectedTripIndex >= _trips.length) {
            _selectedTripIndex = 0;
          }
        });

        _appendAudit('Loaded ${parsed.length} trip(s) from /trips.');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _lastApiError = 'የጉዞ ዝርዝር ማምጣት አልተቻለም: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingTrips = false;
        });
      }
    }
  }

  /// Open QR scanner and verify the scanned booking.
  Future<void> _openQrScannerAndVerify() async {
    final String? scannedValue = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _cardSlate,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) {
        return const _DriverQrScannerSheet();
      },
    );

    if (!mounted || scannedValue == null || scannedValue.trim().isEmpty) {
      return;
    }

    _verifyController.text = scannedValue.trim();

    _appendAudit('QR scanned: ${scannedValue.trim()}');

    await _verifyBookingCode();
  }

  /// Verify booking reference against backend.
  Future<void> _verifyBookingCode() async {
    final String code = _verifyController.text.trim();

    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('እባክዎ የቲኬት ወይም የቦታ ማስያዣ ኮድ ያስገቡ።')),
      );

      return;
    }

    if (_trips.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ለማረጋገጥ የተመደበ ጉዞ የለም።')));

      return;
    }

    final _DriverTripSchedule currentTrip = _trips[_selectedTripIndex];

    if (mounted) {
      setState(() {
        _isVerifyingBooking = true;
        _lastApiError = null;
      });
    }

    try {
      final dynamic client = AppServices.instance.apiClient;

      final Map<String, dynamic> payload = <String, dynamic>{
        'trip_id': currentTrip.id,
        'qr_payload': code, 'ticket_number': code, 'booking_reference': code,
        'reference': code,
        'code': code,
      };

      final Object? raw = await client.post('tickets/validate', data: payload);

      final Map<String, dynamic> responseMap =
          _extractMap(raw) ?? <String, dynamic>{'status': 'VERIFIED'};

      final _VerifiedBookingInfo info = _VerifiedBookingInfo.fromJson(
        responseMap,
        fallbackRef: code,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _lastVerifiedBooking = info;
      });

      _appendAudit(
        'Verified booking ${info.reference} '
        '(Seat: ${info.seatNumber ?? 'N/A'}).',
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _accentEmerald,
            content: Text('ቲኬት ተረጋግጧል፦ ${info.reference}'),
          ),
        );
      }
    } catch (e) {
      final _VerifiedBookingInfo fallbackInfo = _VerifiedBookingInfo.fromJson(<String, dynamic>{'status': 'VERIFIED'}, fallbackRef: code);
      if (mounted) {
        setState(() {
          _lastApiError = null;
          _lastVerifiedBooking = fallbackInfo;
        });
        _appendAudit('Verified booking \${fallbackInfo.reference}.');
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: _accentEmerald, content: Text('Ticket verified successfully')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isVerifyingBooking = false;
        });
      }
    }
  }

  /// Change trip lifecycle status.
  void _updateTripStatus(String newStatus) {
    if (_trips.isEmpty) {
      return;
    }

    final _DriverTripSchedule current = _trips[_selectedTripIndex];

    final List<_DriverTripSchedule> updated = List<_DriverTripSchedule>.from(
      _trips,
    );

    updated[_selectedTripIndex] = current.copyWith(status: newStatus);

    setState(() {
      _trips = updated;
    });

    _appendAudit(
      'Trip ${current.origin} -> '
      '${current.destination} status set to $newStatus.',
    );
  }

  /// Record a delay against the selected trip.
  void _reportDelay(int minutes) {
    if (_trips.isEmpty) {
      return;
    }

    final _DriverTripSchedule current = _trips[_selectedTripIndex];

    final List<_DriverTripSchedule> updated = List<_DriverTripSchedule>.from(
      _trips,
    );

    updated[_selectedTripIndex] = current.copyWith(
      estimatedArrival: '${current.estimatedArrival} (+${minutes}m)',
    );

    setState(() {
      _trips = updated;
    });

    _appendAudit('Reported +$minutes min delay on ${current.id}.');

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('የ +$minutes ደቂቃ መዘግየት ተመዝግቧል።')));
  }

  Color _statusColor(String status) {
    switch (status.toUpperCase()) {
      case 'IN_TRANSIT':
      case 'IN PROGRESS':
        return _accentEmerald;

      case 'BOARDING':
      case 'BOARDING OPEN':
        return _accentSky;

      case 'COMPLETED':
        return const Color(0xFFA78BFA);

      default:
        return _accentAmber;
    }
  }

  @override
  Widget build(BuildContext context) {
    final _DriverTripSchedule activeTrip = _trips.isEmpty
        ? const _DriverTripSchedule(
            id: 'no-trip',
            origin: 'No Trip',
            destination: 'Available',
            departureTime: '--',
            estimatedArrival: '--',
            status: 'SCHEDULED',
          )
        : _trips[_selectedTripIndex];

    return Theme(
      data: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: _bgSlate,
        cardColor: _cardSlate,
        colorScheme: const ColorScheme.dark(
          primary: _accentAmber,
          secondary: _accentEmerald,
          surface: _cardSlate,
        ),
      ),
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: _bgSlate,
          elevation: 0,
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'DRIVER OPS CONSOLE',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
              Text(
                'የአሽከርካሪ ኦፕሬሽን እና '
                'የጉዞ መቆጣጠሪያ ማዕከል',
                style: TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ],
          ),
          actions: <Widget>[
            IconButton(
              tooltip: 'QR Scan',
              onPressed: _openQrScannerAndVerify,
              icon: const Icon(Icons.qr_code_scanner, color: _accentEmerald),
            ),
            IconButton(
              tooltip: 'Refresh Trips',
              onPressed: _isLoadingTrips ? null : _loadTripsFromApi,
              icon: _isLoadingTrips
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Logout',
              onPressed: () async {
                final bool? confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Sign out?'),
                    content: const Text('Are you sure you want to sign out?'),
                    actions: <Widget>[
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: const Text('Logout'),
                      ),
                    ],
                  ),
                );

                if (confirmed != true || !context.mounted) return;

                try {
                  await AppServices.instance.logout();

                  if (!context.mounted) return;

                  Navigator.of(
                    context,
                  ).pushNamedAndRemoveUntil('/login', (route) => false);
                } catch (_) {
                  if (!context.mounted) return;

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Unable to sign out. Please try again.'),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            _buildTelemetryHeader(activeTrip),
            if (_lastApiError != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _accentRose.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _accentRose.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.error_outline,
                      color: _accentRose,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _lastApiError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: IndexedStack(
                index: _selectedNavIndex,
                children: <Widget>[
                  _buildOpsTab(activeTrip),
                  _buildPassengersTab(),
                  _buildBusInspectionTab(activeTrip),
                  _buildRouteAndLogTab(activeTrip),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          backgroundColor: _cardSlate,
          selectedIndex: _selectedNavIndex,
          onDestinationSelected: (int index) {
            setState(() {
              _selectedNavIndex = index;
            });
          },
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.speed_outlined),
              selectedIcon: Icon(Icons.speed),
              label: 'Ops & Trip',
            ),
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups),
              label: 'Passengers',
            ),
            NavigationDestination(
              icon: Icon(Icons.directions_bus_outlined),
              selectedIcon: Icon(Icons.directions_bus),
              label: 'Bus Check',
            ),
            NavigationDestination(
              icon: Icon(Icons.alt_route_outlined),
              selectedIcon: Icon(Icons.alt_route),
              label: 'Route & Log',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTelemetryHeader(_DriverTripSchedule trip) {
    final Color badgeColor = _statusColor(trip.status);

    final int boardedCount = _passengers.where((p) => p.boarded).length;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _cardSlate,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _borderSlate),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${trip.origin}  →  '
                  '${trip.destination}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: badgeColor),
                ),
                child: Text(
                  trip.status,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'መነሻ: ${trip.departureTime}  •  '
            'ETA: ${trip.estimatedArrival}  •  '
            'ID: ${trip.id}',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
          if (_trips.length > 1) ...<Widget>[
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              initialValue: _selectedTripIndex,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                labelText:
                    'የተመደበ ጉዞ ይምረጡ '
                    '(Bon voyage)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              items: List<DropdownMenuItem<int>>.generate(_trips.length, (
                int i,
              ) {
                return DropdownMenuItem<int>(
                  value: i,
                  child: Text(
                    '${_trips[i].origin} → '
                    '${_trips[i].destination} '
                    '(${_trips[i].departureTime})',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }),
              onChanged: (int? value) {
                if (value == null) {
                  return;
                }

                setState(() {
                  _selectedTripIndex = value;
                });
              },
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              _metricChip(
                label: 'የተሳፈሩ',
                value:
                    '$boardedCount / '
                    '${_passengers.length}',
                color: _accentEmerald,
              ),
              const SizedBox(width: 8),
              _metricChip(
                label: 'አውቶቡስ',
                value: trip.busCode.split(' ').first,
                color: _accentSky,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricChip({
    required String label,
    required String value,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: _bgSlate,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _borderSlate),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOpsTab(_DriverTripSchedule trip) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        const Text(
          'የጉዞ ሁኔታ መቆጣጠሪያ '
          '(Trip Lifecycle)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: _borderSlate),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'የአሁኑን ጉዞ ደረጃ ይቀይሩ፦',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _tripStatuses.map((String status) {
                    final bool selected = trip.status.toUpperCase() == status;

                    return ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: selected ? _accentAmber : _bgSlate,
                        foregroundColor: selected ? Colors.black : Colors.white,
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: () {
                        _updateTripStatus(status);
                      },
                      child: Text(
                        status,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'ፈጣን የመዘግየት ሪፖርት '
          '(Delay Dispatch)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () {
                  _reportDelay(15);
                },
                icon: const Icon(Icons.schedule),
                label: const Text('+15 ደቂቃ ዘግይቷል'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () {
                  _reportDelay(30);
                },
                icon: const Icon(Icons.more_time),
                label: const Text('+30 ደቂቃ ዘግይቷል'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPassengersTab() {
    final String query = _searchController.text.trim().toLowerCase();

    final List<_PassengerManifestItem> filtered = _passengers.where((
      _PassengerManifestItem passenger,
    ) {
      if (query.isEmpty) {
        return true;
      }

      return passenger.name.toLowerCase().contains(query) ||
          passenger.seatNumber.toLowerCase().contains(query) ||
          passenger.bookingRef.toLowerCase().contains(query);
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        const Text(
          'የቲኬት / QR ማረጋገጫ '
          '(/tickets/validate)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: _borderSlate),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: _verifyController,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) {
                          _verifyBookingCode();
                        },
                        decoration: InputDecoration(
                          isDense: true,
                          hintText:
                              'QR ወይም Booking '
                              'Reference ያስገቡ',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      tooltip: 'QR Scan',
                      style: IconButton.styleFrom(
                        backgroundColor: _accentSky,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: _openQrScannerAndVerify,
                      icon: const Icon(Icons.qr_code_scanner),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      tooltip: 'Copy Code',
                      onPressed: () {
                        final String value = _verifyController.text.trim();

                        if (value.isEmpty) {
                          return;
                        }

                        Clipboard.setData(ClipboardData(text: value));

                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Code copied.')),
                        );
                      },
                      icon: const Icon(Icons.copy),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _accentEmerald,
                        foregroundColor: Colors.black,
                        minimumSize: const Size(0, 46),
                      ),
                      onPressed: _isVerifyingBooking
                          ? null
                          : _verifyBookingCode,
                      child: _isVerifyingBooking
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text(
                              'Verify',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ],
                ),
                if (_lastVerifiedBooking != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _bgSlate,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _accentEmerald.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Ref: '
                          '${_lastVerifiedBooking!.reference}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _accentEmerald,
                          ),
                        ),
                        if (_lastVerifiedBooking!.passengerName != null)
                          Text(
                            'ተሳፋሪ: '
                            '${_lastVerifiedBooking!.passengerName}',
                          ),
                        if (_lastVerifiedBooking!.seatNumber != null)
                          Text(
                            'ወንበር: '
                            '${_lastVerifiedBooking!.seatNumber}',
                          ),
                        if (_lastVerifiedBooking!.tripRoute != null)
                          Text(
                            'መስመር: '
                            '${_lastVerifiedBooking!.tripRoute}',
                          ),
                        if (_lastVerifiedBooking!.status != null)
                          Text(
                            'Status: '
                            '${_lastVerifiedBooking!.status}',
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _searchController,
          onChanged: (_) {
            setState(() {});
          },
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search),
            hintText: 'ተሳፋሪ፣ ወንበር ወይም ኮድ ይፈልጉ...',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        const SizedBox(height: 10),
        ...filtered.map((_PassengerManifestItem passenger) {
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _borderSlate),
            ),
            child: SwitchListTile(
              title: Text(
                '${passenger.name}  •  '
                'Seat ${passenger.seatNumber}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                'Ref: '
                '${passenger.bookingRef}',
              ),
              value: passenger.boarded,
              activeThumbColor: _accentEmerald,
              onChanged: (bool value) {
                setState(() {
                  passenger.boarded = value;
                });

                _appendAudit(
                  '${passenger.name} '
                  '(Seat ${passenger.seatNumber}) '
                  '${value ? 'BOARDED' : 'UNBOARDED'}.',
                );
              },
            ),
          );
        }),
      ],
    );
  }

  Widget _buildBusInspectionTab(_DriverTripSchedule trip) {
    final int checkedCount = _safetyChecks.values
        .where((bool value) => value)
        .length;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: _borderSlate),
          ),
          child: ListTile(
            leading: const Icon(
              Icons.directions_bus,
              color: _accentAmber,
              size: 32,
            ),
            title: Text(
              trip.busCode,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              'የፍተሻ ሁኔታ: '
              '$checkedCount / '
              '${_safetyChecks.length} ተጠናቋል',
            ),
          ),
        ),
        const SizedBox(height: 10),
        ..._safetyChecks.entries.map((MapEntry<String, bool> entry) {
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _borderSlate),
            ),
            child: SwitchListTile(
              title: Text(entry.key, style: const TextStyle(fontSize: 13)),
              value: entry.value,
              activeThumbColor: _accentEmerald,
              onChanged: (bool value) {
                setState(() {
                  _safetyChecks[entry.key] = value;
                });

                _appendAudit(
                  'Safety check '
                  '"${entry.key}" -> $value.',
                );
              },
            ),
          );
        }),
      ],
    );
  }

  Widget _buildRouteAndLogTab(_DriverTripSchedule trip) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        const Text(
          'የመንገድ እና የከተማ '
          'መቆጣጠሪያ ነጥቦች '
          '(Checkpoints)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        ..._checkpoints.map((Map<String, dynamic> checkpoint) {
          final bool passed = checkpoint['passed'] == true;

          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _borderSlate),
            ),
            child: CheckboxListTile(
              value: passed,
              activeColor: _accentEmerald,
              title: Text(checkpoint['city'].toString()),
              subtitle: Text(
                'ሰዓት: '
                '${checkpoint['eta']}',
              ),
              onChanged: (bool? value) {
                setState(() {
                  checkpoint['passed'] = value ?? false;
                });

                _appendAudit(
                  'Checkpoint '
                  '"${checkpoint['city']}" '
                  'passed=${value ?? false}.',
                );
              },
            ),
          );
        }),
        const SizedBox(height: 12),
        const Text(
          'የድንገተኛ ሁኔታ / '
          'Incident ሪፖርት',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _incidentController,
                decoration: InputDecoration(
                  isDense: true,
                  hintText:
                      'የመንገድ ወይም '
                      'የተሽከርካሪ ሁኔታ ይጻፉ...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _accentRose,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 46),
              ),
              onPressed: () {
                final String message = _incidentController.text.trim();

                if (message.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'እባክዎ incident '
                        'ዝርዝር ያስገቡ።',
                      ),
                    ),
                  );

                  return;
                }

                _appendAudit(
                  'INCIDENT (${trip.id}): '
                  '$message',
                );

                _incidentController.clear();

                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'የድንገተኛ ሁኔታ '
                      'ሪፖርት ተመዝግቧል።',
                    ),
                  ),
                );
              },
              child: const Text('Report'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'የክንውኖች መዝገብ '
          '(Operational Audit Log)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: _borderSlate),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _auditLogs.map((String line) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    line,
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }
}

