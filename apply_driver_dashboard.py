
from pathlib import Path
from datetime import datetime
import shutil

ROOT = Path(__file__).resolve().parent

def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8-sig")

def replace_once(source, old, new, label):
    count = source.count(old)
    if count != 1:
        raise RuntimeError(
            f"{label}: expected exactly 1 match, found {count}. No files changed."
        )
    return source.replace(old, new, 1)

changes = {}

# ---------------------------------------------------------------------
# 1. Backend: secure driver-only trips endpoint
# ---------------------------------------------------------------------
p = "backend/app/api/trips.py"
s = read(p)

s = replace_once(
    s,
    "from app.database import get_db\n",
    "from app.database import get_db\nfrom app.dependencies import CurrentDriver\n",
    "Backend CurrentDriver import",
)

endpoint = '''

# ===========================================================================
# Driver's assigned trips
# ===========================================================================

@router.get(
    "/driver/me",
    summary="List authenticated driver's assigned trips",
    description=(
        "Return only trips assigned to the authenticated driver, "
        "with pagination and optional status/departure filters."
    ),
)
def list_driver_trips(
    current_driver: CurrentDriver,
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    trip_status: str | None = Query(None, alias="status"),
    departure_from: datetime | None = Query(None),
    departure_to: datetime | None = Query(None),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return trips assigned to the authenticated driver only."""
    _check_departure_window(departure_from, departure_to)

    departure_column = _required_column(Trip, "departure_at")
    primary_key = _required_column(Trip, "id")
    driver_column = _required_column(Trip, "driver_id")
    status_column = _model_column(Trip, "status")

    try:
        statement = select(Trip).where(
            driver_column == current_driver.id
        )

        if trip_status is not None:
            if status_column is None:
                raise HTTPException(
                    status_code=500,
                    detail="Trip status filtering is not configured.",
                )
            statement = statement.where(
                func.lower(cast(status_column, String))
                == _normalize_status(trip_status)
            )

        if departure_from is not None:
            statement = statement.where(
                departure_column >= departure_from
            )

        if departure_to is not None:
            statement = statement.where(
                departure_column <= departure_to
            )

        total = (
            db.scalar(
                select(func.count()).select_from(
                    statement.order_by(None).subquery()
                )
            )
            or 0
        )

        items = list(
            db.scalars(
                statement
                .order_by(departure_column.asc(), primary_key.asc())
                .offset((page - 1) * page_size)
                .limit(page_size)
            ).all()
        )

        return _serialize_page(
            items,
            page=page,
            page_size=page_size,
            total=total,
            db=db,
        )

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception(
            "Failed to list assigned trips for authenticated driver"
        )
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Assigned trips are temporarily unavailable.",
        ) from None


'''

s = replace_once(
    s,
    "# ===========================================================================\n# Trip details\n",
    endpoint + "# ===========================================================================\n# Trip details\n",
    "Driver endpoint insertion",
)
changes[p] = s

# ---------------------------------------------------------------------
# 2. Flutter transport service
# ---------------------------------------------------------------------
p = "mobile/lib/services/transport_service.dart"
s = read(p)

s = replace_once(
    s,
    "  static const String trips = 'trips';\n",
    "  static const String trips = 'trips';\n"
    "  static const String driverTrips = '$trips/driver/me';\n",
    "Driver trips API route",
)

method = '''
  /// Retrieves trips assigned to the authenticated driver.
  ///
  /// Backend path: GET /api/v1/trips/driver/me
  /// The backend determines the driver from the authenticated session.
  Future<TripPage> getDriverTrips({
    int page = defaultPage,
    int pageSize = defaultPageSize,
    Map<String, dynamic>? filters,
    CancelToken? cancelToken,
  }) async {
    _validatePagination(page: page, pageSize: pageSize);

    final queryParameters = <String, dynamic>{
      'page': page,
      'page_size': pageSize,
    };

    if (filters != null) {
      for (final entry in filters.entries) {
        final key = entry.key.trim();
        if (key.isEmpty || entry.value == null) continue;
        queryParameters[key] = entry.value;
      }
    }

    try {
      final response = await _apiClient.get<dynamic>(
        TransportApiRoutes.driverTrips,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );

      return _parseTripPage(
        response.data,
        requestedPage: page,
        requestedPageSize: pageSize,
      );
    } on DioException catch (error) {
      throw _mapDioException(error);
    } on TransportServiceException {
      rethrow;
    } on FormatException catch (error) {
      throw TransportServiceException(
        message: 'The server returned an invalid assigned trips response.',
        cause: error,
      );
    } catch (error) {
      throw TransportServiceException(
        message: 'Unable to retrieve your assigned trips.',
        cause: error,
      );
    }
  }

'''

s = replace_once(
    s,
    "  /// Retrieves one trip by its backend ID.\n",
    method + "  /// Retrieves one trip by its backend ID.\n",
    "Driver trips service method",
)
changes[p] = s

# ---------------------------------------------------------------------
# 3. Flutter route registration
# ---------------------------------------------------------------------
p = "mobile/lib/core/app_router.dart"
s = read(p)

s = replace_once(
    s,
    "  static const String management = '/management';\n",
    "  static const String management = '/management';\n"
    "  static const String driverDashboard = '/driver-dashboard';\n",
    "Driver route constant",
)

s = replace_once(
    s,
    "    management,\n  };\n",
    "    management,\n    driverDashboard,\n  };\n",
    "Driver route registration",
)
changes[p] = s

# ---------------------------------------------------------------------
# 4. Full Driver Dashboard screen
# ---------------------------------------------------------------------
p = "mobile/lib/screens/driver_dashboard_screen.dart"

dashboard = r'''import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../models/trip.dart';
import '../services/transport_service.dart';

enum _DriverTripFilter { all, upcoming, inProgress, completed }

class DriverDashboardScreen extends StatefulWidget {
  const DriverDashboardScreen({super.key});

  @override
  State<DriverDashboardScreen> createState() =>
      _DriverDashboardScreenState();
}

class _DriverDashboardScreenState extends State<DriverDashboardScreen> {
  final AppServices _services = AppServices.instance;

  List<Trip> _trips = const [];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  _DriverTripFilter _filter = _DriverTripFilter.all;

  Map<String, dynamic>? get _user => _services.authService.currentUser;

  String get _driverName {
    final user = _user;
    if (user == null) return 'Driver';

    for (final key in ['full_name', 'name', 'first_name', 'username']) {
      final value = user[key]?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return 'Driver';
  }

  @override
  void initState() {
    super.initState();
    _loadTrips();
  }

  Future<void> _loadTrips({bool refresh = false}) async {
    if (!mounted) return;

    setState(() {
      if (refresh) {
        _refreshing = true;
      } else {
        _loading = true;
      }
      _error = null;
    });

    try {
      final page = await _services.transportService.getDriverTrips(
        page: 1,
        pageSize: 100,
      );

      if (!mounted) return;
      setState(() {
        _trips = page.items;
        _loading = false;
        _refreshing = false;
        _error = null;
      });
    } on TransportServiceException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = 'Unable to load assigned trips. Please try again.';
      });
    }
  }

  bool _isInProgress(Trip trip) {
    final status = trip.status.trim().toLowerCase();
    return status == 'boarding' ||
        status == 'departed' ||
        status == 'in_progress';
  }

  bool _isUpcoming(Trip trip) {
    final status = trip.status.trim().toLowerCase();
    return status == 'scheduled' || status == 'delayed';
  }

  List<Trip> get _filteredTrips {
    switch (_filter) {
      case _DriverTripFilter.upcoming:
        return _trips.where(_isUpcoming).toList();
      case _DriverTripFilter.inProgress:
        return _trips.where(_isInProgress).toList();
      case _DriverTripFilter.completed:
        return _trips.where((trip) => trip.isCompleted).toList();
      case _DriverTripFilter.all:
        return _trips;
    }
  }

  int get _upcomingCount => _trips.where(_isUpcoming).length;
  int get _inProgressCount => _trips.where(_isInProgress).length;
  int get _completedCount =>
      _trips.where((trip) => trip.isCompleted).length;

  String _dateTime(DateTime value) {
    final local = value.toLocal();
    final date =
        '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/'
        '${local.year}';
    final time =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date • $time';
  }

  Color _statusColor(String status) {
    switch (status.trim().toLowerCase()) {
      case 'completed':
      case 'arrived':
        return Colors.green;
      case 'departed':
      case 'in_progress':
        return Colors.blue;
      case 'boarding':
        return Colors.deepPurple;
      case 'cancelled':
        return Colors.red;
      case 'delayed':
        return Colors.orange;
      default:
        return const Color(0xFF176B50);
    }
  }

  String _statusLabel(String status) {
    final normalized = status.trim().replaceAll('_', ' ');
    if (normalized.isEmpty) return 'Unknown';
    return normalized[0].toUpperCase() + normalized.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7F6),
      appBar: AppBar(
        title: const Text(
          'Driver Dashboard',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: const Color(0xFF176B50),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Refresh trips',
            onPressed: _refreshing ? null : () => _loadTrips(refresh: true),
            icon: _refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadTrips(refresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
          children: [
            _buildGreeting(theme),
            const SizedBox(height: 20),
            _buildStatistics(),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Assigned trips',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '${_trips.length} total',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.grey.shade700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildFilters(),
            const SizedBox(height: 14),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _buildError()
            else if (_filteredTrips.isEmpty)
              _buildEmpty()
            else
              ..._filteredTrips.map(_buildTripCard),
          ],
        ),
      ),
    );
  }

  Widget _buildGreeting(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF176B50),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 27,
            backgroundColor: Colors.white24,
            child: Icon(Icons.directions_bus, color: Colors.white, size: 29),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Welcome back,',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 3),
                Text(
                  _driverName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Your assigned trips at a glance',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatistics() {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.85,
      children: [
        _statCard('Total trips', _trips.length, Icons.route),
        _statCard('Upcoming', _upcomingCount, Icons.schedule),
        _statCard('In progress', _inProgressCount, Icons.directions_bus),
        _statCard('Completed', _completedCount, Icons.check_circle_outline),
      ],
    );
  }

  Widget _statCard(String label, int count, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: const Color(0xFFE6ECE8)),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF176B50), size: 25),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey.shade700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters() {
    final options = <_DriverTripFilter, String>{
      _DriverTripFilter.all: 'All',
      _DriverTripFilter.upcoming: 'Upcoming',
      _DriverTripFilter.inProgress: 'In progress',
      _DriverTripFilter.completed: 'Completed',
    };

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: options.entries.map((entry) {
          final selected = _filter == entry.key;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(entry.value),
              selected: selected,
              onSelected: (_) => setState(() => _filter = entry.key),
              selectedColor: const Color(0xFFDCEDE5),
              labelStyle: TextStyle(
                color: selected
                    ? const Color(0xFF176B50)
                    : Colors.grey.shade800,
                fontWeight: FontWeight.w600,
              ),
              side: BorderSide(
                color: selected
                    ? const Color(0xFF176B50)
                    : const Color(0xFFE0E5E2),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildTripCard(Trip trip) {
    final statusColor = _statusColor(trip.status);
    final plate = trip.registrationPlate?.trim();
    final vehicle = trip.displayVehicle;

    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFE6ECE8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  trip.displayRoute,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _statusLabel(trip.status),
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          _detailRow(
            Icons.calendar_month_outlined,
            _dateTime(trip.departureAt),
          ),
          const SizedBox(height: 9),
          _detailRow(Icons.directions_bus_outlined, vehicle),
          if (plate != null && plate.isNotEmpty) ...[
            const SizedBox(height: 9),
            _detailRow(Icons.confirmation_number_outlined, plate),
          ],
          const SizedBox(height: 9),
          _detailRow(
            Icons.event_seat_outlined,
            '${trip.availableSeats} available seats',
          ),
          const SizedBox(height: 9),
          _detailRow(
            Icons.payments_outlined,
            '${trip.currency} ${trip.fare.toStringAsFixed(2)}',
          ),
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String value) {
    return Row(
      children: [
        Icon(icon, size: 17, color: Colors.grey.shade600),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            value,
            style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          const Icon(Icons.cloud_off_outlined, size: 40, color: Colors.red),
          const SizedBox(height: 10),
          const Text(
            'Could not load assigned trips',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 7),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _loadTrips(),
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF176B50),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(
            Icons.directions_bus_outlined,
            size: 45,
            color: Colors.grey.shade500,
          ),
          const SizedBox(height: 12),
          const Text(
            'No trips found',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            _filter == _DriverTripFilter.all
                ? 'No trips have been assigned to your driver account yet.'
                : 'There are no trips in this category.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade700),
          ),
        ],
      ),
    );
  }
}
'''

changes[p] = dashboard

# ---------------------------------------------------------------------
# 5. Main: driver role detection and login routing
# ---------------------------------------------------------------------
p = "mobile/lib/main.dart"
s = read(p)

s = replace_once(
    s,
    "import 'screens/home_screen.dart';\n",
    "import 'screens/home_screen.dart';\n"
    "import 'screens/driver_dashboard_screen.dart';\n",
    "Driver dashboard import",
)

driver_helper = '''

bool _isDriverLoginPayload(Object? payload, AppServices services) {
  final candidates = <Map<String, dynamic>>[];

  if (payload is Map<String, dynamic>) {
    if (payload['user'] is Map<String, dynamic>) {
      candidates.add(payload['user'] as Map<String, dynamic>);
    }
    if (payload['data'] is Map<String, dynamic>) {
      candidates.add(payload['data'] as Map<String, dynamic>);
    }
    candidates.add(payload);
  }

  final currentUser = services.authService.currentUser;
  if (currentUser != null) {
    candidates.add(currentUser);
  }

  for (final map in candidates) {
    final role = (map['role'] ?? '').toString().trim().toLowerCase();
    if (role == 'driver') return true;
  }

  return false;
}
'''

s = replace_once(
    s,
    "\nFuture<List<AuditLogEntry>> _fetchAuditLogsFromApi",
    driver_helper + "\nFuture<List<AuditLogEntry>> _fetchAuditLogsFromApi",
    "Driver role helper",
)

s = replace_once(
    s,
    """          final String targetRoute = _isAdminLoginPayload(payload, services)
              ? AppRoutes.management
              : AppRoutes.home;
""",
    """          final String targetRoute;
          if (_isAdminLoginPayload(payload, services)) {
            targetRoute = AppRoutes.management;
          } else if (_isDriverLoginPayload(payload, services)) {
            targetRoute = AppRoutes.driverDashboard;
          } else {
            targetRoute = AppRoutes.home;
          }
""",
    "Role-based login redirect",
)

s = replace_once(
    s,
    """      AppRoutes.management: (_) => AuditLogsScreen(
        logLoader: () => _fetchAuditLogsFromApi(services),
      ),
""",
    """      AppRoutes.management: (_) => AuditLogsScreen(
        logLoader: () => _fetchAuditLogsFromApi(services),
      ),
      AppRoutes.driverDashboard: (_) => const DriverDashboardScreen(),
""",
    "Driver dashboard route builder",
)

changes[p] = s

# ---------------------------------------------------------------------
# Validate all patches before writing anything.
# ---------------------------------------------------------------------
for rel, content in changes.items():
    if not content:
        raise RuntimeError(f"Empty output for {rel}")

stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
backup_root = ROOT / "backups" / f"driver_dashboard_{stamp}"

for rel in changes:
    source = ROOT / rel
    backup = backup_root / rel
    backup.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, backup)

for rel, content in changes.items():
    target = ROOT / rel
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content, encoding="utf-8", newline="\n")
    print(f"UPDATED: {rel}")

print()
print(f"BACKUPS: {backup_root}")
print("Driver Dashboard implementation files updated.")
