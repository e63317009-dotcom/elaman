import 'package:flutter/material.dart';

/// SmartTrip Ethiopia — Management Dashboard
///
/// Features:
/// - Responsive Material 3 dashboard
/// - Management overview and summary statistics
/// - Search and category/status filtering
/// - Bus, route, trip, driver, booking and payment records
/// - Record details, editing, deletion and status-change callbacks
/// - Loading, error, empty and refresh states
/// - Accessible labels and confirmation dialogs
///
/// Integration:
/// Supply records and callbacks from your existing application services.
/// This screen does not make assumptions about API endpoints or database IDs.

typedef ManagementRefreshCallback = Future<List<ManagementRecord>> Function();

typedef ManagementCreateCallback = Future<void> Function();

typedef ManagementRecordCallback =
    Future<void> Function(ManagementRecord record);

typedef ManagementStatusCallback =
    Future<void> Function(ManagementRecord record, String newStatus);

enum ManagementRecordType { bus, route, trip, driver, booking, payment }

extension ManagementRecordTypeLabel on ManagementRecordType {
  String get label {
    switch (this) {
      case ManagementRecordType.bus:
        return 'Buses';
      case ManagementRecordType.route:
        return 'Routes';
      case ManagementRecordType.trip:
        return 'Trips';
      case ManagementRecordType.driver:
        return 'Drivers';
      case ManagementRecordType.booking:
        return 'Bookings';
      case ManagementRecordType.payment:
        return 'Payments';
    }
  }

  IconData get icon {
    switch (this) {
      case ManagementRecordType.bus:
        return Icons.directions_bus_rounded;
      case ManagementRecordType.route:
        return Icons.route_rounded;
      case ManagementRecordType.trip:
        return Icons.map_rounded;
      case ManagementRecordType.driver:
        return Icons.badge_rounded;
      case ManagementRecordType.booking:
        return Icons.confirmation_number_rounded;
      case ManagementRecordType.payment:
        return Icons.payments_rounded;
    }
  }
}

/// A UI-facing management record.
///
/// Map your existing API response/model into this class in your service layer.
/// Keep the original database ID in [id]; do not substitute display labels.
class ManagementRecord {
  const ManagementRecord({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.updatedAt,
    this.location,
    this.reference,
    this.amount,
    this.currency = 'ETB',
  });

  final String id;
  final ManagementRecordType type;
  final String title;
  final String subtitle;
  final String status;
  final DateTime updatedAt;
  final String? location;
  final String? reference;
  final double? amount;
  final String currency;

  ManagementRecord copyWith({String? status, DateTime? updatedAt}) {
    return ManagementRecord(
      id: id,
      type: type,
      title: title,
      subtitle: subtitle,
      status: status ?? this.status,
      updatedAt: updatedAt ?? this.updatedAt,
      location: location,
      reference: reference,
      amount: amount,
      currency: currency,
    );
  }
}

class ManagementScreen extends StatefulWidget {
  const ManagementScreen({
    super.key,
    this.initialRecords = const [],
    this.onRefresh,
    this.onCreate,
    this.onOpen,
    this.onEdit,
    this.onDelete,
    this.onChangeStatus,
    this.initialLoading = false,
    this.errorMessage,
  });

  /// Initial data supplied by the parent or service layer.
  final List<ManagementRecord> initialRecords;

  /// Fetches the latest records when refresh is requested.
  final ManagementRefreshCallback? onRefresh;

  /// Opens the application's create-record workflow.
  final ManagementCreateCallback? onCreate;

  /// Opens a record's detail screen.
  final ManagementRecordCallback? onOpen;

  /// Opens the application's edit-record workflow.
  final ManagementRecordCallback? onEdit;

  /// Deletes a record through the application service.
  final ManagementRecordCallback? onDelete;

  /// Persists a status change through the application service.
  final ManagementStatusCallback? onChangeStatus;

  final bool initialLoading;
  final String? errorMessage;

  @override
  State<ManagementScreen> createState() => _ManagementScreenState();
}

class _ManagementScreenState extends State<ManagementScreen> {
  late List<ManagementRecord> _records;

  String _searchQuery = '';
  String _selectedCategory = 'All';
  String _selectedStatus = 'All';

  bool _isLoading = false;
  String? _errorMessage;

  final TextEditingController _searchController = TextEditingController();

  static const List<String> _categories = [
    'All',
    'Buses',
    'Routes',
    'Trips',
    'Drivers',
    'Bookings',
    'Payments',
  ];

  static const List<String> _statuses = [
    'All',
    'Active',
    'Available',
    'Pending',
    'Confirmed',
    'Cancelled',
    'Inactive',
    'Maintenance',
    'Failed',
    'Completed',
    'Reserved',
  ];

  @override
  void initState() {
    super.initState();
    _records = List<ManagementRecord>.of(widget.initialRecords);
    _isLoading = widget.initialLoading;
    _errorMessage = widget.errorMessage;
  }

  @override
  void didUpdateWidget(covariant ManagementScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.initialRecords != widget.initialRecords) {
      _records = List<ManagementRecord>.of(widget.initialRecords);
    }

    if (oldWidget.initialLoading != widget.initialLoading) {
      _isLoading = widget.initialLoading;
    }

    if (oldWidget.errorMessage != widget.errorMessage) {
      _errorMessage = widget.errorMessage;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<ManagementRecord> get _filteredRecords {
    final query = _searchQuery.trim().toLowerCase();

    return _records.where((record) {
      final matchesCategory =
          _selectedCategory == 'All' || record.type.label == _selectedCategory;

      final matchesStatus =
          _selectedStatus == 'All' ||
          record.status.toLowerCase() == _selectedStatus.toLowerCase();

      final searchableText = [
        record.id,
        record.title,
        record.subtitle,
        record.status,
        record.location ?? '',
        record.reference ?? '',
        record.type.label,
      ].join(' ').toLowerCase();

      final matchesSearch = query.isEmpty || searchableText.contains(query);

      return matchesCategory && matchesStatus && matchesSearch;
    }).toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  int _countForStatus(String status) {
    return _records
        .where((record) => record.status.toLowerCase() == status.toLowerCase())
        .length;
  }

  int _countForType(ManagementRecordType type) {
    return _records.where((record) => record.type == type).length;
  }

  Future<void> _refreshRecords() async {
    if (widget.onRefresh == null) {
      _showMessage('Connect the refresh action to your management service.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final records = await widget.onRefresh!();

      if (!mounted) return;

      setState(() {
        _records = List<ManagementRecord>.of(records);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = 'Unable to load management records. Please try again.';
      });
    }
  }

  Future<void> _createRecord() async {
    if (widget.onCreate == null) {
      _showMessage('Connect this action to your create-record workflow.');
      return;
    }

    try {
      await widget.onCreate!();
    } catch (error) {
      if (!mounted) return;
      _showMessage('Unable to start the create-record workflow.');
    }
  }

  Future<void> _openRecord(ManagementRecord record) async {
    if (widget.onOpen == null) {
      _showMessage('Connect this action to your record details screen.');
      return;
    }

    try {
      await widget.onOpen!(record);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Unable to open this record.');
    }
  }

  Future<void> _editRecord(ManagementRecord record) async {
    if (widget.onEdit == null) {
      _showMessage('Connect this action to your edit-record workflow.');
      return;
    }

    try {
      await widget.onEdit!(record);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Unable to edit this record.');
    }
  }

  Future<void> _confirmDelete(ManagementRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(Icons.delete_outline_rounded),
          title: const Text('Delete record?'),
          content: Text(
            'Are you sure you want to delete "${record.title}"? '
            'This action may not be reversible.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    if (widget.onDelete == null) {
      _showMessage('Connect deletion to your backend service first.');
      return;
    }

    try {
      await widget.onDelete!(record);

      if (!mounted) return;

      setState(() {
        _records.removeWhere((item) => item.id == record.id);
      });

      _showMessage('Record deleted successfully.');
    } catch (error) {
      if (!mounted) return;
      _showMessage('Deletion failed. Please try again.');
    }
  }

  Future<void> _changeStatus(ManagementRecord record, String newStatus) async {
    if (record.status.toLowerCase() == newStatus.toLowerCase()) return;

    if (widget.onChangeStatus == null) {
      _showMessage('Connect status changes to your backend service first.');
      return;
    }

    try {
      await widget.onChangeStatus!(record, newStatus);

      if (!mounted) return;

      setState(() {
        final index = _records.indexWhere((item) => item.id == record.id);

        if (index != -1) {
          _records[index] = record.copyWith(
            status: newStatus,
            updatedAt: DateTime.now(),
          );
        }
      });

      _showMessage('Status updated successfully.');
    } catch (error) {
      if (!mounted) return;
      _showMessage('Status update failed. Please try again.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  void _clearFilters() {
    setState(() {
      _searchQuery = '';
      _selectedCategory = 'All';
      _selectedStatus = 'All';
      _searchController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text(
          'Management',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: 'Refresh management records',
            onPressed: _isLoading ? null : _refreshRecords,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createRecord,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Create'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshRecords,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    _buildWelcomeHeader(theme),
                    const SizedBox(height: 20),
                    _buildSummaryGrid(),
                    const SizedBox(height: 24),
                    _buildCategoryOverview(theme),
                    const SizedBox(height: 24),
                    _buildSectionHeading(
                      title: 'Records',
                      subtitle:
                          '${_filteredRecords.length} record(s) displayed',
                    ),
                    const SizedBox(height: 14),
                    _buildSearchAndFilters(),
                    const SizedBox(height: 16),
                    if (_isLoading) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: 20),
                    ],
                    if (_errorMessage != null && !_isLoading)
                      _buildErrorState(theme),
                    if (_errorMessage == null || _isLoading) ...[
                      if (!_isLoading && _filteredRecords.isEmpty)
                        _buildEmptyState(theme)
                      else
                        ..._filteredRecords.map(
                          (record) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _buildRecordCard(record, theme),
                          ),
                        ),
                    ],
                    const SizedBox(height: 16),
                    _buildFooter(theme),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeHeader(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primary,
            colorScheme.primary.withValues(alpha: 0.78),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.onPrimary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.admin_panel_settings_rounded,
                  color: colorScheme.onPrimary,
                  size: 30,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.onPrimary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'SMARTTRIP ETHIOPIA',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onPrimary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            'Operations dashboard',
            style: theme.textTheme.headlineSmall?.copyWith(
              color: colorScheme.onPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Manage transport operations, monitor records, '
            'and keep your travel services organized.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onPrimary.withValues(alpha: 0.9),
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Icon(
                Icons.inventory_2_outlined,
                size: 18,
                color: colorScheme.onPrimary,
              ),
              const SizedBox(width: 8),
              Text(
                '${_records.length} total records',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colorScheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryGrid() {
    final cards = [
      _SummaryData(
        title: 'Total records',
        value: _records.length.toString(),
        icon: Icons.storage_rounded,
        color: Colors.blue,
      ),
      _SummaryData(
        title: 'Active',
        value: _countForStatus('active').toString(),
        icon: Icons.check_circle_outline_rounded,
        color: Colors.green,
      ),
      _SummaryData(
        title: 'Pending',
        value: _countForStatus('pending').toString(),
        icon: Icons.hourglass_top_rounded,
        color: Colors.orange,
      ),
      _SummaryData(
        title: 'Cancelled',
        value: _countForStatus('cancelled').toString(),
        icon: Icons.cancel_outlined,
        color: Colors.red,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 800
            ? 4
            : constraints.maxWidth >= 480
            ? 2
            : 2;

        const spacing = 12.0;
        final cardWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards.map((data) {
            return SizedBox(width: cardWidth, child: _buildSummaryCard(data));
          }).toList(),
        );
      },
    );
  }

  Widget _buildSummaryCard(_SummaryData data) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: data.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(data.icon, color: data.color, size: 22),
            ),
            const SizedBox(height: 18),
            Text(
              data.value,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              data.title,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryOverview(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeading(
          title: 'Management modules',
          subtitle: 'Select a module to filter its records',
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 116,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: ManagementRecordType.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final type = ManagementRecordType.values[index];
              final selected = _selectedCategory == type.label;

              return Semantics(
                button: true,
                selected: selected,
                label: '${type.label}, ${_countForType(type)} records',
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _selectedCategory = selected ? 'All' : type.label;
                    });
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 112,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: selected
                          ? colorScheme.primaryContainer
                          : colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: selected
                            ? colorScheme.primary
                            : colorScheme.outlineVariant,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Icon(
                          type.icon,
                          color: selected
                              ? colorScheme.onPrimaryContainer
                              : colorScheme.primary,
                          size: 25,
                        ),
                        Text(
                          type.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? colorScheme.onPrimaryContainer
                                : colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          '${_countForType(type)} records',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeading({
    required String title,
    required String subtitle,
  }) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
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

  Widget _buildSearchAndFilters() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      children: [
        TextField(
          controller: _searchController,
          onChanged: (value) {
            setState(() => _searchQuery = value);
          },
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search records, IDs, routes...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchQuery.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      setState(() {
                        _searchQuery = '';
                        _searchController.clear();
                      });
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            filled: true,
            fillColor: colorScheme.surfaceContainerLow,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final categoryField = DropdownButtonFormField<String>(
              initialValue: _selectedCategory,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Module',
                prefixIcon: Icon(Icons.category_outlined),
                border: OutlineInputBorder(),
              ),
              items: _categories
                  .map(
                    (category) => DropdownMenuItem(
                      value: category,
                      child: Text(category),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(() => _selectedCategory = value);
              },
            );

            final statusField = DropdownButtonFormField<String>(
              initialValue: _selectedStatus,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Status',
                prefixIcon: Icon(Icons.filter_alt_outlined),
                border: OutlineInputBorder(),
              ),
              items: _statuses
                  .map(
                    (status) =>
                        DropdownMenuItem(value: status, child: Text(status)),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(() => _selectedStatus = value);
              },
            );

            if (constraints.maxWidth >= 560) {
              return Row(
                children: [
                  Expanded(child: categoryField),
                  const SizedBox(width: 12),
                  Expanded(child: statusField),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Clear all filters',
                    onPressed: _clearFilters,
                    icon: const Icon(Icons.filter_alt_off_rounded),
                  ),
                ],
              );
            }

            return Column(
              children: [
                categoryField,
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: statusField),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Clear all filters',
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.filter_alt_off_rounded),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        if (_selectedCategory != 'All' ||
            _selectedStatus != 'All' ||
            _searchQuery.isNotEmpty) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.restart_alt_rounded),
              label: const Text('Reset search and filters'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRecordCard(ManagementRecord record, ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: InkWell(
        onTap: () => _openRecord(record),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      record.type.icon,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          record.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          record.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildStatusChip(record.status),
                ],
              ),
              const SizedBox(height: 16),
              if (record.location != null && record.location!.trim().isNotEmpty)
                _buildMetadataRow(Icons.location_on_outlined, record.location!),
              if (record.reference != null &&
                  record.reference!.trim().isNotEmpty)
                _buildMetadataRow(Icons.tag_rounded, record.reference!),
              if (record.amount != null)
                _buildMetadataRow(
                  Icons.payments_outlined,
                  '${record.currency} '
                  '${record.amount!.toStringAsFixed(2)}',
                ),
              _buildMetadataRow(
                Icons.schedule_rounded,
                'Updated ${_formatDate(record.updatedAt)}',
              ),
              const Divider(height: 26),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => _openRecord(record),
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: const Text('View'),
                  ),
                  const Spacer(),
                  PopupMenuButton<String>(
                    tooltip: 'Record actions',
                    onSelected: (action) {
                      switch (action) {
                        case 'edit':
                          _editRecord(record);
                        case 'delete':
                          _confirmDelete(record);
                        case 'active':
                          _changeStatus(record, 'Active');
                        case 'inactive':
                          _changeStatus(record, 'Inactive');
                        case 'cancelled':
                          _changeStatus(record, 'Cancelled');
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          leading: Icon(Icons.edit_outlined),
                          title: Text('Edit record'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      if (record.status.toLowerCase() != 'active')
                        const PopupMenuItem(
                          value: 'active',
                          child: ListTile(
                            leading: Icon(Icons.check_circle_outline),
                            title: Text('Set active'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      if (record.status.toLowerCase() != 'inactive')
                        const PopupMenuItem(
                          value: 'inactive',
                          child: ListTile(
                            leading: Icon(Icons.pause_circle_outline),
                            title: Text('Set inactive'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      if (record.status.toLowerCase() != 'cancelled')
                        const PopupMenuItem(
                          value: 'cancelled',
                          child: ListTile(
                            leading: Icon(Icons.cancel_outlined),
                            title: Text('Cancel record'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          leading: Icon(
                            Icons.delete_outline,
                            color: Colors.red,
                          ),
                          title: Text('Delete record'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                    icon: const Icon(Icons.more_horiz_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetadataRow(IconData icon, String text) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        children: [
          Icon(icon, size: 17, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip(String status) {
    final theme = Theme.of(context);
    final normalized = status.toLowerCase();

    Color foreground;
    Color background;

    switch (normalized) {
      case 'active':
      case 'available':
      case 'confirmed':
      case 'completed':
        foreground = Colors.green.shade800;
        background = Colors.green.shade100;
      case 'pending':
      case 'reserved':
      case 'maintenance':
        foreground = Colors.orange.shade900;
        background = Colors.orange.shade100;
      case 'cancelled':
      case 'failed':
      case 'inactive':
        foreground = Colors.red.shade800;
        background = Colors.red.shade100;
      default:
        foreground = theme.colorScheme.onSurfaceVariant;
        background = theme.colorScheme.surfaceContainerHighest;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        status.isEmpty ? 'Unknown' : status,
        style: theme.textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            _searchQuery.isNotEmpty ||
                    _selectedCategory != 'All' ||
                    _selectedStatus != 'All'
                ? Icons.search_off_rounded
                : Icons.inventory_2_outlined,
            size: 48,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            _searchQuery.isNotEmpty ||
                    _selectedCategory != 'All' ||
                    _selectedStatus != 'All'
                ? 'No matching records'
                : 'No management records yet',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _searchQuery.isNotEmpty ||
                    _selectedCategory != 'All' ||
                    _selectedStatus != 'All'
                ? 'Try another search term or reset your filters.'
                : 'Records will appear here when provided by your service.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          if (_searchQuery.isNotEmpty ||
              _selectedCategory != 'All' ||
              _selectedStatus != 'All')
            OutlinedButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.restart_alt_rounded),
              label: const Text('Reset filters'),
            )
          else
            FilledButton.icon(
              onPressed: _createRecord,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create record'),
            ),
        ],
      ),
    );
  }

  Widget _buildErrorState(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 42,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(height: 12),
          Text(
            'Unable to load records',
            style: theme.textTheme.titleMedium?.copyWith(
              color: colorScheme.onErrorContainer,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _errorMessage!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onErrorContainer,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _refreshRecords,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'SmartTrip Ethiopia • Transport management',
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final localDate = date.toLocal();

    String twoDigits(int value) => value.toString().padLeft(2, '0');

    return '${localDate.year}-'
        '${twoDigits(localDate.month)}-'
        '${twoDigits(localDate.day)} '
        '${twoDigits(localDate.hour)}:'
        '${twoDigits(localDate.minute)}';
  }
}

class _SummaryData {
  const _SummaryData({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;
}
