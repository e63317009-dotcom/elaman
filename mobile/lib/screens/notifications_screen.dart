import 'package:flutter/material.dart';

/// SmartTrip Ethiopia — Professional Notification Center.
///
/// Features:
/// - Booking, payment, trip, security and system notifications
/// - Search and category filters
/// - Read/unread filtering
/// - Mark individual notifications as read
/// - Mark all notifications as read
/// - Delete notifications with confirmation
/// - Pull-to-refresh and loading/error/empty states
/// - Accessible labels and responsive Material 3 UI
/// - Callback-based integration with existing backend services
///
/// This screen does not assume API endpoints or access PostgreSQL directly.

enum SmartTripNotificationType {
  booking,
  payment,
  trip,
  cancellation,
  promotion,
  security,
  system,
}

extension SmartTripNotificationTypeInfo on SmartTripNotificationType {
  String get label {
    switch (this) {
      case SmartTripNotificationType.booking:
        return 'Bookings';
      case SmartTripNotificationType.payment:
        return 'Payments';
      case SmartTripNotificationType.trip:
        return 'Trips';
      case SmartTripNotificationType.cancellation:
        return 'Cancellations';
      case SmartTripNotificationType.promotion:
        return 'Offers';
      case SmartTripNotificationType.security:
        return 'Security';
      case SmartTripNotificationType.system:
        return 'System';
    }
  }

  IconData get icon {
    switch (this) {
      case SmartTripNotificationType.booking:
        return Icons.confirmation_number_rounded;
      case SmartTripNotificationType.payment:
        return Icons.payments_rounded;
      case SmartTripNotificationType.trip:
        return Icons.directions_bus_rounded;
      case SmartTripNotificationType.cancellation:
        return Icons.event_busy_rounded;
      case SmartTripNotificationType.promotion:
        return Icons.local_offer_rounded;
      case SmartTripNotificationType.security:
        return Icons.shield_outlined;
      case SmartTripNotificationType.system:
        return Icons.notifications_active_outlined;
    }
  }
}

/// UI representation of a notification.
///
/// Map your existing API response or model to this class in the service layer.
/// Keep the backend notification ID as [id].
class SmartTripNotification {
  const SmartTripNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    required this.createdAt,
    this.isRead = false,
    this.referenceId,
    this.actionLabel,
    this.priority = NotificationPriority.normal,
  });

  final String id;
  final String title;
  final String message;
  final SmartTripNotificationType type;
  final DateTime createdAt;
  final bool isRead;
  final String? referenceId;
  final String? actionLabel;
  final NotificationPriority priority;

  SmartTripNotification copyWith({bool? isRead}) {
    return SmartTripNotification(
      id: id,
      title: title,
      message: message,
      type: type,
      createdAt: createdAt,
      isRead: isRead ?? this.isRead,
      referenceId: referenceId,
      actionLabel: actionLabel,
      priority: priority,
    );
  }
}

enum NotificationPriority { normal, important, urgent }

typedef NotificationRefreshCallback =
    Future<List<SmartTripNotification>> Function();

typedef NotificationActionCallback =
    Future<void> Function(SmartTripNotification notification);

typedef NotificationBulkActionCallback = Future<void> Function();

typedef NotificationOpenCallback =
    Future<void> Function(SmartTripNotification notification);

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    this.initialNotifications = const [],
    this.onRefresh,
    this.onMarkRead,
    this.onMarkAllRead,
    this.onDelete,
    this.onOpen,
    this.initialLoading = false,
    this.errorMessage,
  });

  final List<SmartTripNotification> initialNotifications;

  /// Fetches the latest notifications from the application's service.
  final NotificationRefreshCallback? onRefresh;

  /// Persists an individual notification's read state.
  final NotificationActionCallback? onMarkRead;

  /// Persists the read state for all notifications.
  final NotificationBulkActionCallback? onMarkAllRead;

  /// Deletes a notification through the application's service.
  final NotificationActionCallback? onDelete;

  /// Opens the related booking, payment, trip, or detail screen.
  final NotificationOpenCallback? onOpen;

  final bool initialLoading;
  final String? errorMessage;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late List<SmartTripNotification> _notifications;

  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';
  SmartTripNotificationType? _selectedType;
  bool _unreadOnly = false;
  bool _isLoading = false;
  bool _isMarkingAll = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _notifications = List<SmartTripNotification>.of(
      widget.initialNotifications,
    );
    _isLoading = widget.initialLoading;
    _errorMessage = widget.errorMessage;
  }

  @override
  void didUpdateWidget(covariant NotificationsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.initialNotifications != widget.initialNotifications) {
      _notifications = List<SmartTripNotification>.of(
        widget.initialNotifications,
      );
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

  int get _unreadCount =>
      _notifications.where((notification) => !notification.isRead).length;

  int get _readCount =>
      _notifications.where((notification) => notification.isRead).length;

  List<SmartTripNotification> get _filteredNotifications {
    final query = _searchQuery.trim().toLowerCase();

    final filtered = _notifications.where((notification) {
      final matchesType =
          _selectedType == null || notification.type == _selectedType;

      final matchesRead = !_unreadOnly || !notification.isRead;

      final searchableContent = [
        notification.id,
        notification.title,
        notification.message,
        notification.type.label,
        notification.referenceId ?? '',
      ].join(' ').toLowerCase();

      final matchesSearch = query.isEmpty || searchableContent.contains(query);

      return matchesType && matchesRead && matchesSearch;
    }).toList();

    filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return filtered;
  }

  Future<void> _refreshNotifications() async {
    final refresh = widget.onRefresh;

    if (refresh == null) {
      _showMessage('Connect refresh to your notification service.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final result = await refresh();

      if (!mounted) return;

      setState(() {
        _notifications = List<SmartTripNotification>.of(result);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _errorMessage = 'Unable to load notifications. Please try again.';
      });
    }
  }

  Future<void> _markAsRead(SmartTripNotification notification) async {
    if (notification.isRead) return;

    final callback = widget.onMarkRead;

    if (callback == null) {
      _showMessage('Connect this action to your notification service.');
      return;
    }

    try {
      await callback(notification);

      if (!mounted) return;

      setState(() {
        _replaceNotification(notification.copyWith(isRead: true));
      });
    } catch (error) {
      if (!mounted) return;
      _showMessage('Unable to update this notification.');
    }
  }

  Future<void> _markAllAsRead() async {
    if (_unreadCount == 0 || _isMarkingAll) return;

    final callback = widget.onMarkAllRead;

    if (callback == null) {
      _showMessage('Connect this action to your notification service.');
      return;
    }

    setState(() => _isMarkingAll = true);

    try {
      await callback();

      if (!mounted) return;

      setState(() {
        _notifications = _notifications
            .map((notification) => notification.copyWith(isRead: true))
            .toList();
        _isMarkingAll = false;
      });

      _showMessage('All notifications marked as read.');
    } catch (error) {
      if (!mounted) return;

      setState(() => _isMarkingAll = false);
      _showMessage('Unable to mark all notifications as read.');
    }
  }

  Future<void> _openNotification(SmartTripNotification notification) async {
    if (!notification.isRead) {
      await _markAsRead(notification);
      if (!mounted) return;
    }

    final callback = widget.onOpen;

    if (callback == null) {
      _showMessage('Connect this action to the relevant details screen.');
      return;
    }

    try {
      await callback(notification);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Unable to open this notification.');
    }
  }

  Future<void> _confirmDelete(SmartTripNotification notification) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(Icons.delete_outline_rounded),
          title: const Text('Delete notification?'),
          content: Text(
            'Delete "${notification.title}" from your notifications?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep'),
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

    final callback = widget.onDelete;

    if (callback == null) {
      _showMessage('Connect deletion to your notification service.');
      return;
    }

    try {
      await callback(notification);

      if (!mounted) return;

      setState(() {
        _notifications.removeWhere((item) => item.id == notification.id);
      });

      _showMessage('Notification deleted.');
    } catch (error) {
      if (!mounted) return;
      _showMessage('Unable to delete this notification.');
    }
  }

  void _replaceNotification(SmartTripNotification updated) {
    final index = _notifications.indexWhere(
      (notification) => notification.id == updated.id,
    );

    if (index != -1) {
      _notifications[index] = updated;
    }
  }

  void _clearFilters() {
    setState(() {
      _searchQuery = '';
      _searchController.clear();
      _selectedType = null;
      _unreadOnly = false;
    });
  }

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
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Notifications',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          if (_unreadCount > 0)
            IconButton(
              tooltip: 'Mark all notifications as read',
              onPressed: _isMarkingAll ? null : _markAllAsRead,
              icon: _isMarkingAll
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.done_all_rounded),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshNotifications,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    _buildOverview(theme),
                    const SizedBox(height: 22),
                    _buildSearchField(theme),
                    const SizedBox(height: 14),
                    _buildReadFilter(theme),
                    const SizedBox(height: 14),
                    _buildCategoryFilters(theme),
                    const SizedBox(height: 22),
                    _buildListHeading(theme),
                    const SizedBox(height: 12),
                    if (_isLoading) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: 16),
                    ],
                    if (_errorMessage != null && !_isLoading)
                      _buildErrorState(theme),
                    if (_errorMessage == null || _isLoading) ...[
                      if (!_isLoading && _filteredNotifications.isEmpty)
                        _buildEmptyState(theme)
                      else
                        ..._filteredNotifications.map(
                          (notification) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _buildNotificationCard(notification, theme),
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

  Widget _buildOverview(ThemeData theme) {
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
                  Icons.notifications_active_rounded,
                  color: colorScheme.onPrimary,
                  size: 30,
                ),
              ),
              const Spacer(),
              if (_unreadCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.onPrimary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Text(
                    '$_unreadCount unread',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            'Stay informed',
            style: theme.textTheme.headlineSmall?.copyWith(
              color: colorScheme.onPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Keep track of your bookings, payments, trip updates, '
            'and important SmartTrip announcements.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onPrimary.withValues(alpha: 0.9),
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _buildOverviewMetric(
                  theme,
                  label: 'Total',
                  value: _notifications.length.toString(),
                  icon: Icons.notifications_outlined,
                ),
              ),
              Container(
                width: 1,
                height: 40,
                color: colorScheme.onPrimary.withValues(alpha: 0.2),
              ),
              Expanded(
                child: _buildOverviewMetric(
                  theme,
                  label: 'Unread',
                  value: _unreadCount.toString(),
                  icon: Icons.mark_email_unread_outlined,
                ),
              ),
              Container(
                width: 1,
                height: 40,
                color: colorScheme.onPrimary.withValues(alpha: 0.2),
              ),
              Expanded(
                child: _buildOverviewMetric(
                  theme,
                  label: 'Read',
                  value: _readCount.toString(),
                  icon: Icons.drafts_outlined,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewMetric(
    ThemeData theme, {
    required String label,
    required String value,
    required IconData icon,
  }) {
    final color = theme.colorScheme.onPrimary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 7),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _searchQuery = value),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search notifications...',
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
    );
  }

  Widget _buildReadFilter(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.mark_email_unread_outlined),
        title: const Text(
          'Unread only',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text('Show $_unreadCount unread notifications'),
        value: _unreadOnly,
        onChanged: (value) => setState(() => _unreadOnly = value),
      ),
    );
  }

  Widget _buildCategoryFilters(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Categories',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: const Text('All'),
                  selected: _selectedType == null,
                  onSelected: (_) {
                    setState(() => _selectedType = null);
                  },
                ),
              ),
              ...SmartTripNotificationType.values.map((type) {
                final selected = _selectedType == type;

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    avatar: Icon(type.icon, size: 17),
                    label: Text(type.label),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        _selectedType = selected ? null : type;
                      });
                    },
                  ),
                );
              }),
            ],
          ),
        ),
        if (_searchQuery.isNotEmpty ||
            _selectedType != null ||
            _unreadOnly) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.filter_alt_off_rounded),
              label: const Text('Clear filters'),
            ),
          ),
        ],
        const SizedBox(height: 4),
        Divider(color: colorScheme.outlineVariant),
      ],
    );
  }

  Widget _buildListHeading(ThemeData theme) {
    return Row(
      children: [
        Expanded(
          child: Text(
            'Your notifications',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Text(
          '${_filteredNotifications.length} shown',
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildNotificationCard(
    SmartTripNotification notification,
    ThemeData theme,
  ) {
    final colorScheme = theme.colorScheme;
    final accent = _typeColor(notification.type);
    final isUnread = !notification.isRead;

    return Semantics(
      container: true,
      label:
          '${isUnread ? 'Unread notification. ' : 'Read notification. '}'
          '${notification.type.label}. '
          '${notification.title}. ${notification.message}',
      child: Card(
        elevation: 0,
        color: isUnread
            ? colorScheme.primaryContainer.withValues(alpha: 0.24)
            : colorScheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isUnread
                ? colorScheme.primary.withValues(alpha: 0.35)
                : colorScheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: InkWell(
          onTap: () => _openNotification(notification),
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
                        color: accent.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(
                        notification.type.icon,
                        color: accent,
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  notification.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: isUnread
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (isUnread) ...[
                                const SizedBox(width: 8),
                                Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 7,
                            runSpacing: 5,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _buildTypeChip(notification.type, accent),
                              if (notification.priority !=
                                  NotificationPriority.normal)
                                _buildPriorityChip(
                                  notification.priority,
                                  theme,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Notification actions',
                      onSelected: (action) {
                        if (action == 'read') {
                          _markAsRead(notification);
                        } else if (action == 'delete') {
                          _confirmDelete(notification);
                        } else if (action == 'open') {
                          _openNotification(notification);
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'open',
                          child: ListTile(
                            leading: Icon(Icons.open_in_new_rounded),
                            title: Text('Open'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        if (isUnread)
                          const PopupMenuItem(
                            value: 'read',
                            child: ListTile(
                              leading: Icon(Icons.mark_email_read_outlined),
                              title: Text('Mark as read'),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'delete',
                          child: ListTile(
                            leading: Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.red,
                            ),
                            title: Text('Delete'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  notification.message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                if (notification.referenceId != null &&
                    notification.referenceId!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.tag_rounded,
                        size: 16,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Reference: ${notification.referenceId}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _formatRelativeTime(notification.createdAt),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (notification.actionLabel != null &&
                        notification.actionLabel!.trim().isNotEmpty)
                      TextButton(
                        onPressed: () => _openNotification(notification),
                        child: Text(notification.actionLabel!),
                      )
                    else if (isUnread)
                      TextButton.icon(
                        onPressed: () => _markAsRead(notification),
                        icon: const Icon(Icons.done_rounded, size: 17),
                        label: const Text('Mark read'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTypeChip(SmartTripNotificationType type, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        type.label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildPriorityChip(NotificationPriority priority, ThemeData theme) {
    final isUrgent = priority == NotificationPriority.urgent;
    final color = isUrgent ? Colors.red : Colors.orange;

    final label = isUrgent ? 'Urgent' : 'Important';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isUrgent ? Icons.priority_high_rounded : Icons.flag_outlined,
            size: 13,
            color: color,
          ),
          const SizedBox(width: 3),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Color _typeColor(SmartTripNotificationType type) {
    switch (type) {
      case SmartTripNotificationType.booking:
        return Colors.blue;
      case SmartTripNotificationType.payment:
        return Colors.green;
      case SmartTripNotificationType.trip:
        return Colors.teal;
      case SmartTripNotificationType.cancellation:
        return Colors.red;
      case SmartTripNotificationType.promotion:
        return Colors.deepPurple;
      case SmartTripNotificationType.security:
        return Colors.orange;
      case SmartTripNotificationType.system:
        return Colors.indigo;
    }
  }

  Widget _buildEmptyState(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    final hasFilters =
        _searchQuery.isNotEmpty || _selectedType != null || _unreadOnly;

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
            hasFilters
                ? Icons.search_off_rounded
                : Icons.notifications_none_rounded,
            size: 52,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            hasFilters ? 'No matching notifications' : 'You are all caught up',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasFilters
                ? 'Try a different search or clear your filters.'
                : 'New booking, payment, and trip updates will appear here.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          if (hasFilters) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.filter_alt_off_rounded),
              label: const Text('Clear filters'),
            ),
          ],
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
            'Unable to load notifications',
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
            onPressed: _refreshNotifications,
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
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          'SmartTrip Ethiopia • Stay informed, travel confidently',
          textAlign: TextAlign.center,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  String _formatRelativeTime(DateTime dateTime) {
    final now = DateTime.now();
    final date = dateTime.toLocal();
    final difference = now.difference(date);

    if (difference.isNegative) {
      return _formatDate(date);
    }

    if (difference.inSeconds < 60) {
      return 'Just now';
    }

    if (difference.inMinutes < 60) {
      final minutes = difference.inMinutes;
      return '$minutes minute${minutes == 1 ? '' : 's'} ago';
    }

    if (difference.inHours < 24) {
      final hours = difference.inHours;
      return '$hours hour${hours == 1 ? '' : 's'} ago';
    }

    if (difference.inDays == 1) {
      return 'Yesterday, ${_formatTime(date)}';
    }

    if (difference.inDays < 7) {
      return '${difference.inDays} days ago';
    }

    return _formatDate(date);
  }

  String _formatDate(DateTime date) {
    String twoDigits(int value) => value.toString().padLeft(2, '0');

    return '${date.year}-${twoDigits(date.month)}-'
        '${twoDigits(date.day)} ${_formatTime(date)}';
  }

  String _formatTime(DateTime date) {
    String twoDigits(int value) => value.toString().padLeft(2, '0');

    return '${twoDigits(date.hour)}:${twoDigits(date.minute)}';
  }
}
