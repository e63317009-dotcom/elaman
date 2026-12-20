import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/app_router.dart';
import '../core/api_client.dart';

/// SmartTrip Ethiopia — Administrative Dashboard.
///
/// Features:
/// - Live dashboard statistics.
/// - User, company, vehicle, route and trip records.
/// - Server-side pagination.
/// - Local record search.
/// - Audit log monitoring.
/// - Loading, empty and error states.
/// - Responsive mobile navigation.
/// - Record detail inspection.
/// - Uses the shared authenticated ApiClient.
///
/// Security:
/// - Backend administrator authorization remains authoritative.
/// - No credentials or access tokens are stored in this screen.
/// - No unsupported create, update or delete operations are exposed.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final ApiClient _api = AppServices.instance.apiClient;
  final TextEditingController _searchController = TextEditingController();

  int _selectedIndex = 0;

  bool _dashboardLoading = false;
  bool _recordsLoading = false;
  bool _auditLoading = false;

  String? _dashboardError;
  String? _recordsError;
  String? _auditError;

  Map<String, dynamic> _dashboardTotals = {};

  List<Map<String, dynamic>> _records = [];
  List<Map<String, dynamic>> _auditLogs = [];

  String _selectedResource = 'users';
  String _searchQuery = '';

  int _currentPage = 1;
  int _totalPages = 1;
  int _totalItems = 0;

  static const int _pageSize = 20;

  static const List<_AdminResource> _resources = [
    _AdminResource(
      key: 'users',
      title: 'Users',
      description: 'Registered platform users',
      icon: Icons.people_alt_outlined,
    ),
    _AdminResource(
      key: 'companies',
      title: 'Companies',
      description: 'Transport companies',
      icon: Icons.business_outlined,
    ),
    _AdminResource(
      key: 'vehicles',
      title: 'Vehicles',
      description: 'Registered transport vehicles',
      icon: Icons.directions_bus_outlined,
    ),
    _AdminResource(
      key: 'routes',
      title: 'Routes',
      description: 'Transport routes',
      icon: Icons.route_outlined,
    ),
    _AdminResource(
      key: 'trips',
      title: 'Trips',
      description: 'Scheduled transport trips',
      icon: Icons.directions_transit_outlined,
    ),
  ];

  static const List<_AdminNavigationItem> _navigation = [
    _AdminNavigationItem(
      title: 'Overview',
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard_rounded,
    ),
    _AdminNavigationItem(
      title: 'Records',
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2_rounded,
    ),
    _AdminNavigationItem(
      title: 'Audit Logs',
      icon: Icons.history_outlined,
      selectedIcon: Icons.history_rounded,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------
  // API
  // ------------------------------------------------------------------

  Future<void> _loadDashboard() async {
    setState(() {
      _dashboardLoading = true;
      _dashboardError = null;
    });

    try {
      final response = await _api.get<dynamic>('management/dashboard');

      final payload = _asMap(response);
      final totals = _asMap(payload['totals']);

      if (!mounted) return;

      setState(() {
        _dashboardTotals = totals;
        _dashboardLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;

      setState(() {
        _dashboardError = error.message;
        _dashboardLoading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _dashboardError = 'Unable to load dashboard statistics.';
        _dashboardLoading = false;
      });

      debugPrint('[Admin Dashboard] Dashboard error: $error');
    }
  }

  Future<void> _loadRecords({int? page}) async {
    final requestedPage = page ?? _currentPage;

    setState(() {
      _recordsLoading = true;
      _recordsError = null;
    });

    try {
      final response = await _api.get<dynamic>(
        'management/resources/$_selectedResource',
        queryParameters: {'page': requestedPage, 'page_size': _pageSize},
      );

      final payload = _asMap(response);
      final rows = _asList(payload['items']);
      final pagination = _asMap(payload['pagination']);

      final parsedRecords = rows.map(_asMap).toList();

      if (!mounted) return;

      setState(() {
        _records = parsedRecords;
        _currentPage = _asInt(pagination['page'], requestedPage);
        _totalPages = _asInt(pagination['total_pages'], 1);
        _totalItems = _asInt(pagination['total_items'], rows.length);
        _recordsLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;

      setState(() {
        _recordsError = error.message;
        _recordsLoading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _recordsError = 'Unable to load management records.';
        _recordsLoading = false;
      });

      debugPrint('[Admin Dashboard] Records error: $error');
    }
  }

  Future<void> _loadAuditLogs() async {
    setState(() {
      _auditLoading = true;
      _auditError = null;
    });

    try {
      final response = await _api.get<dynamic>(
        'management/audit-logs',
        queryParameters: const {'page': 1, 'page_size': 50},
      );

      final payload = _asMap(response);
      final rows = _asList(payload['items']);
      final parsedLogs = rows.map(_asMap).toList();

      if (!mounted) return;

      setState(() {
        _auditLogs = parsedLogs;
        _auditLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;

      setState(() {
        _auditError = error.message;
        _auditLoading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _auditError = 'Unable to load audit logs.';
        _auditLoading = false;
      });

      debugPrint('[Admin Dashboard] Audit log error: $error');
    }
  }

  Future<void> _refreshCurrentPage() async {
    switch (_selectedIndex) {
      case 0:
        await _loadDashboard();
        break;
      case 1:
        await _loadRecords();
        break;
      case 2:
        await _loadAuditLogs();
        break;
    }
  }

  void _selectNavigation(int index) {
    if (index == _selectedIndex) return;

    setState(() {
      _selectedIndex = index;
    });

    switch (index) {
      case 0:
        _loadDashboard();
        break;
      case 1:
        _loadRecords(page: 1);
        break;
      case 2:
        _loadAuditLogs();
        break;
    }
  }

  void _selectResource(String? resource) {
    if (resource == null || resource == _selectedResource) return;

    setState(() {
      _selectedResource = resource;
      _currentPage = 1;
      _records = [];
      _searchQuery = '';
      _searchController.clear();
    });

    _loadRecords(page: 1);
  }

  // ------------------------------------------------------------------
  // Safe response parsing
  // ------------------------------------------------------------------

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }

    if (value is Map) {
      return value.map<String, dynamic>(
        (key, item) => MapEntry(key.toString(), item),
      );
    }

    return <String, dynamic>{};
  }

  List<dynamic> _asList(dynamic value) {
    return value is List ? value : <dynamic>[];
  }

  int _asInt(dynamic value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  String _displayValue(dynamic value) {
    if (value == null) return 'Not available';

    if (value is Map || value is List) {
      return value.toString();
    }

    final text = value.toString().trim();

    if (text.isEmpty || text.toLowerCase() == 'null') {
      return 'Not available';
    }

    return text;
  }

  String _formatLabel(String value) {
    return value
        .replaceAll('_', ' ')
        .split(' ')
        .where((word) => word.isNotEmpty)
        .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' ');
  }

  String _formatDate(dynamic value) {
    if (value == null) return 'Not available';

    final date = DateTime.tryParse(value.toString());

    if (date == null) return value.toString();

    final local = date.toLocal();

    String two(int number) => number.toString().padLeft(2, '0');

    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  String _recordTitle(Map<String, dynamic> record) {
    const preferredFields = [
      'name',
      'full_name',
      'title',
      'email',
      'company_name',
      'registration_number',
      'plate_number',
      'reference',
      'id',
    ];

    for (final field in preferredFields) {
      final value = record[field];

      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }

    return 'Unnamed record';
  }

  String _recordSubtitle(Map<String, dynamic> record) {
    const preferredFields = [
      'email',
      'phone',
      'description',
      'address',
      'origin',
      'departure',
      'registration_number',
    ];

    for (final field in preferredFields) {
      final value = record[field];

      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }

    return 'ID: ${_displayValue(record['id'])}';
  }

  List<Map<String, dynamic>> get _filteredRecords {
    if (_searchQuery.trim().isEmpty) return _records;

    final query = _searchQuery.toLowerCase().trim();

    return _records.where((record) {
      return record.entries.any(
        (entry) => entry.value.toString().toLowerCase().contains(query),
      );
    }).toList();
  }

  Future<void> _logout() async {
    await AppServices.instance.logout();

    if (!mounted) return;

    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
  }

  // ------------------------------------------------------------------
  // Main interface
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 700;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFF176B50),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.admin_panel_settings_rounded,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 11),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SmartTrip Admin',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Management Dashboard',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refreshCurrentPage,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Row(
          children: [
            if (isWide) _buildNavigationRail(),
            Expanded(
              child: Column(
                children: [
                  if (!isWide) _buildMobileNavigation(),
                  Expanded(child: _buildCurrentPage()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavigationRail() {
    return NavigationRail(
      selectedIndex: _selectedIndex,
      onDestinationSelected: _selectNavigation,
      labelType: NavigationRailLabelType.all,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      leading: const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Icon(
          Icons.directions_bus_rounded,
          size: 30,
          color: Color(0xFF176B50),
        ),
      ),
      destinations: _navigation.map((item) {
        return NavigationRailDestination(
          icon: Icon(item.icon),
          selectedIcon: Icon(item.selectedIcon),
          label: Text(item.title),
        );
      }).toList(),
    );
  }

  Widget _buildMobileNavigation() {
    return NavigationBar(
      selectedIndex: _selectedIndex,
      onDestinationSelected: _selectNavigation,
      height: 66,
      destinations: _navigation.map((item) {
        return NavigationDestination(
          icon: Icon(item.icon),
          selectedIcon: Icon(item.selectedIcon),
          label: item.title,
        );
      }).toList(),
    );
  }

  Widget _buildCurrentPage() {
    switch (_selectedIndex) {
      case 0:
        return _buildOverviewPage();
      case 1:
        return _buildRecordsPage();
      case 2:
        return _buildAuditPage();
      default:
        return _buildOverviewPage();
    }
  }

  // ------------------------------------------------------------------
  // Overview
  // ------------------------------------------------------------------

  Widget _buildOverviewPage() {
    final theme = Theme.of(context);

    return RefreshIndicator(
      onRefresh: _loadDashboard,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Dashboard Overview',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Monitor SmartTrip Ethiopia operations and records.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          if (_dashboardLoading) const LinearProgressIndicator(),
          if (_dashboardError != null)
            _buildErrorCard(_dashboardError!, _loadDashboard),
          if (!_dashboardLoading && _dashboardError == null)
            _buildStatisticsGrid(),
          const SizedBox(height: 28),
          _buildSectionHeading('Management resources', 'View platform records'),
          const SizedBox(height: 12),
          ..._resources.map(_buildResourceShortcut),
          const SizedBox(height: 22),
          _buildInformationCard(),
          const SizedBox(height: 24),
          _buildFooter(),
        ],
      ),
    );
  }

  Widget _buildStatisticsGrid() {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 1000
        ? 3
        : width >= 600
        ? 2
        : 2;

    final statistics = [
      _AdminStatistic(
        title: 'Users',
        value: _dashboardTotals['users'],
        icon: Icons.people_alt_outlined,
        color: const Color(0xFF2463A6),
      ),
      _AdminStatistic(
        title: 'Companies',
        value: _dashboardTotals['transport_companies'],
        icon: Icons.business_outlined,
        color: const Color(0xFF7951A8),
      ),
      _AdminStatistic(
        title: 'Vehicles',
        value: _dashboardTotals['vehicles'],
        icon: Icons.directions_bus_outlined,
        color: const Color(0xFFB7791F),
      ),
      _AdminStatistic(
        title: 'Routes',
        value: _dashboardTotals['routes'],
        icon: Icons.route_outlined,
        color: const Color(0xFF16836B),
      ),
      _AdminStatistic(
        title: 'Trips',
        value: _dashboardTotals['trips'],
        icon: Icons.directions_transit_outlined,
        color: const Color(0xFFB34D63),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: statistics.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        mainAxisExtent: 125,
      ),
      itemBuilder: (context, index) {
        return _buildStatisticCard(statistics[index]);
      },
    );
  }

  Widget _buildStatisticCard(_AdminStatistic statistic) {
    final theme = Theme.of(context);
    final value = statistic.value?.toString() ?? '0';

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 35,
                height: 35,
                decoration: BoxDecoration(
                  color: statistic.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(statistic.icon, color: statistic.color, size: 20),
              ),
              const Spacer(),
              Icon(
                Icons.trending_up_rounded,
                color: theme.colorScheme.onSurfaceVariant,
                size: 17,
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                statistic.title,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResourceShortcut(_AdminResource resource) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 9),
      color: theme.colorScheme.surfaceContainerLow,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: const Color(0xFF176B50).withValues(alpha: 0.12),
          child: Icon(resource.icon, color: const Color(0xFF176B50)),
        ),
        title: Text(
          resource.title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(resource.description),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () {
          setState(() {
            _selectedIndex = 1;
          });
          _selectResource(resource.key);
        },
      ),
    );
  }

  Widget _buildInformationCard() {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: const Color(0xFF176B50).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.verified_user_outlined,
            color: Color(0xFF176B50),
            size: 25,
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Administrator access',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 5),
                Text(
                  'Management data is retrieved from the secured '
                  'SmartTrip API. Access permissions are verified '
                  'by the backend.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // Records
  // ------------------------------------------------------------------

  Widget _buildRecordsPage() {
    final theme = Theme.of(context);
    final filteredRecords = _filteredRecords;

    return RefreshIndicator(
      onRefresh: _loadRecords,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Management Records',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Browse registered SmartTrip platform resources.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<String>(
            initialValue: _selectedResource,
            decoration: const InputDecoration(
              labelText: 'Resource category',
              prefixIcon: Icon(Icons.category_outlined),
              border: OutlineInputBorder(),
            ),
            items: _resources.map((resource) {
              return DropdownMenuItem<String>(
                value: resource.key,
                child: Text(resource.title),
              );
            }).toList(),
            onChanged: _selectResource,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _searchController,
            onChanged: (value) {
              setState(() {
                _searchQuery = value;
              });
            },
            decoration: InputDecoration(
              hintText: 'Search current page records...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _searchQuery = '';
                        });
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_formatLabel(_selectedResource)} • $_totalItems records',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Page $_currentPage / $_totalPages',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_recordsLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 35),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_recordsError != null)
            _buildErrorCard(_recordsError!, _loadRecords)
          else if (filteredRecords.isEmpty)
            _buildEmptyState(
              _searchQuery.isNotEmpty
                  ? 'No matching records'
                  : 'No records available',
              _searchQuery.isNotEmpty
                  ? 'Try another search term.'
                  : 'There are no records on this page.',
              Icons.inventory_2_outlined,
            )
          else
            ...filteredRecords.map(_buildRecordCard),
          const SizedBox(height: 18),
          if (!_recordsLoading && _recordsError == null) _buildPagination(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildRecordCard(Map<String, dynamic> record) {
    final theme = Theme.of(context);

    final status = record['status']?.toString();
    final title = _recordTitle(record);
    final subtitle = _recordSubtitle(record);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _showRecordDetails(record),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: const Color(
                  0xFF176B50,
                ).withValues(alpha: 0.12),
                child: Icon(
                  _resourceIcon(_selectedResource),
                  color: const Color(0xFF176B50),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (status != null) ...[
                      const SizedBox(height: 8),
                      _buildStatusChip(status),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 5),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }

  IconData _resourceIcon(String resource) {
    for (final item in _resources) {
      if (item.key == resource) return item.icon;
    }
    return Icons.inventory_2_outlined;
  }

  Widget _buildPagination() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: _currentPage > 1 && !_recordsLoading
              ? () => _loadRecords(page: _currentPage - 1)
              : null,
          icon: const Icon(Icons.chevron_left_rounded),
          label: const Text('Previous'),
        ),
        const SizedBox(width: 14),
        Text(
          '$_currentPage of $_totalPages',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 14),
        OutlinedButton.icon(
          onPressed: _currentPage < _totalPages && !_recordsLoading
              ? () => _loadRecords(page: _currentPage + 1)
              : null,
          icon: const Icon(Icons.chevron_right_rounded),
          label: const Text('Next'),
        ),
      ],
    );
  }

  void _showRecordDetails(Map<String, dynamic> record) {
    final theme = Theme.of(context);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.72,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Record Details',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _recordTitle(record),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Divider(height: 25),
                  Expanded(
                    child: ListView(
                      children: record.entries.map((entry) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 15),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _formatLabel(entry.key),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 5),
                              SelectableText(
                                _displayValue(entry.value),
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // Audit logs
  // ------------------------------------------------------------------

  Widget _buildAuditPage() {
    final theme = Theme.of(context);

    return RefreshIndicator(
      onRefresh: _loadAuditLogs,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Audit Logs',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Review recorded administrative and system activities.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          if (_auditLoading)
            const Padding(
              padding: EdgeInsets.all(35),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_auditError != null)
            _buildErrorCard(_auditError!, _loadAuditLogs)
          else if (_auditLogs.isEmpty)
            _buildEmptyState(
              'No audit logs available',
              'Audit records will appear here when available.',
              Icons.history_rounded,
            )
          else
            ..._auditLogs.map(_buildAuditLogCard),
          const SizedBox(height: 25),
          _buildFooter(),
        ],
      ),
    );
  }

  Widget _buildAuditLogCard(Map<String, dynamic> log) {
    final theme = Theme.of(context);

    final action = _firstValue(log, [
      'action',
      'event',
      'activity',
      'operation',
      'description',
    ]);

    final actor = _firstValue(log, [
      'user_email',
      'username',
      'actor',
      'user_id',
      'admin_id',
    ]);

    final timestamp = _firstValue(log, [
      'created_at',
      'timestamp',
      'occurred_at',
      'event_time',
    ]);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      color: theme.colorScheme.surfaceContainerLow,
      child: ListTile(
        contentPadding: const EdgeInsets.all(14),
        leading: CircleAvatar(
          backgroundColor: const Color(0xFF176B50).withValues(alpha: 0.12),
          child: const Icon(Icons.history_rounded, color: Color(0xFF176B50)),
        ),
        title: Text(
          action,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Actor: $actor'),
              const SizedBox(height: 4),
              Text('Time: ${_formatDate(timestamp)}'),
            ],
          ),
        ),
        trailing: IconButton(
          tooltip: 'View details',
          onPressed: () => _showRecordDetails(log),
          icon: const Icon(Icons.visibility_outlined),
        ),
        onTap: () => _showRecordDetails(log),
      ),
    );
  }

  String _firstValue(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];

      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }

    return 'Not available';
  }

  // ------------------------------------------------------------------
  // Shared UI components
  // ------------------------------------------------------------------

  Widget _buildSectionHeading(String title, String subtitle) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusChip(String status) {
    final normalized = status.toLowerCase();

    Color foreground;
    Color background;

    if ([
      'active',
      'available',
      'confirmed',
      'completed',
    ].contains(normalized)) {
      foreground = Colors.green.shade800;
      background = Colors.green.shade100;
    } else if (['pending', 'reserved', 'maintenance'].contains(normalized)) {
      foreground = Colors.orange.shade900;
      background = Colors.orange.shade100;
    } else if ([
      'cancelled',
      'failed',
      'inactive',
      'suspended',
    ].contains(normalized)) {
      foreground = Colors.red.shade800;
      background = Colors.red.shade100;
    } else {
      foreground = Theme.of(context).colorScheme.onSurfaceVariant;
      background = Theme.of(context).colorScheme.surfaceContainerHighest;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        _formatLabel(status),
        style: TextStyle(
          color: foreground,
          fontWeight: FontWeight.w800,
          fontSize: 11,
        ),
      ),
    );
  }

  Widget _buildErrorCard(String message, Future<void> Function() onRetry) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 38,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(height: 12),
          Text(
            'Unable to load data',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onErrorContainer,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onErrorContainer,
            ),
          ),
          const SizedBox(height: 15),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String title, String message, IconData icon) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(30),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(icon, size: 45, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15),
        child: Text(
          'SmartTrip Ethiopia • Administrative Management',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// Private dashboard data classes
// ----------------------------------------------------------------------

class _AdminResource {
  const _AdminResource({
    required this.key,
    required this.title,
    required this.description,
    required this.icon,
  });

  final String key;
  final String title;
  final String description;
  final IconData icon;
}

class _AdminNavigationItem {
  const _AdminNavigationItem({
    required this.title,
    required this.icon,
    required this.selectedIcon,
  });

  final String title;
  final IconData icon;
  final IconData selectedIcon;
}

class _AdminStatistic {
  const _AdminStatistic({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final dynamic value;
  final IconData icon;
  final Color color;
}
