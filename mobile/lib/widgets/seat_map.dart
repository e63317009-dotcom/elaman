import 'package:flutter/material.dart';

import '../models/seat.dart';

/// SmartTrip Ethiopia - Production bus seat map for a 2+2 coach layout.
///
/// Uses the single [Seat] and [SeatStatus] definitions from `models/seat.dart`
/// and sorts seats in natural row/column order (`1A, 1B, 1C, 1D`, `2A...`).
class SeatMap extends StatefulWidget {
  const SeatMap({
    super.key,
    required this.seats,
    required this.onSelectionChanged,
    this.initialSelectedSeatIds = const {},
    this.maxSelectableSeats = 10,
    this.columns = 4,
    this.fallbackBaseFare,
    this.enabled = true,
    this.isLoading = false,
    this.showLegend = true,
    this.showDriver = true,
    this.showFareSummary = true,
    this.currency = 'ETB',
    this.onSeatTap,
  });

  final List<Seat> seats;

  final ValueChanged<List<Seat>> onSelectionChanged;

  final Set<String> initialSelectedSeatIds;

  final int maxSelectableSeats;

  final int columns;

  /// Optional trip base fare used when individual [Seat.baseFare] is null.
  final double? fallbackBaseFare;

  final bool enabled;

  final bool isLoading;

  final bool showLegend;

  final bool showDriver;

  final bool showFareSummary;

  final String currency;

  final ValueChanged<Seat>? onSeatTap;

  @override
  State<SeatMap> createState() => _SeatMapState();
}

class _SeatMapState extends State<SeatMap> {
  static const double _seatSize = 54;
  static const double _seatSpacing = 10;

  final Set<String> _selectedIds = {};
  late List<Seat> _sortedSeats;

  int get _selectionLimit {
    return widget.maxSelectableSeats < 1 ? 1 : widget.maxSelectableSeats;
  }

  int get _effectiveColumns {
    return widget.columns < 1 ? 4 : widget.columns;
  }

  @override
  void initState() {
    super.initState();
    _sortedSeats = Seat.sortCoachSeats(widget.seats);
    _initializeSelection();
  }

  void _initializeSelection() {
    _selectedIds.clear();

    final availableIds = _sortedSeats
        .where((seat) => seat.status == SeatStatus.available)
        .map((seat) => seat.id)
        .toSet();

    for (final id in widget.initialSelectedSeatIds) {
      if (availableIds.contains(id) && _selectedIds.length < _selectionLimit) {
        _selectedIds.add(id);
      }
    }
  }

  @override
  void didUpdateWidget(covariant SeatMap oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.seats != widget.seats) {
      _sortedSeats = Seat.sortCoachSeats(widget.seats);
    }

    if (oldWidget.initialSelectedSeatIds != widget.initialSelectedSeatIds ||
        oldWidget.seats != widget.seats ||
        oldWidget.maxSelectableSeats != widget.maxSelectableSeats) {
      final validIds = _sortedSeats
          .where((seat) => seat.status == SeatStatus.available)
          .map((seat) => seat.id)
          .toSet();

      _selectedIds.removeWhere((id) => !validIds.contains(id));

      if (_selectedIds.length > _selectionLimit) {
        final retained = _selectedIds.take(_selectionLimit).toSet();
        _selectedIds
          ..clear()
          ..addAll(retained);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Seat selection & fare helpers
  // ---------------------------------------------------------------------------

  double _seatFare(Seat seat) {
    return seat.effectiveTotalFare(fallbackBaseFare: widget.fallbackBaseFare);
  }

  void _toggleSeat(Seat seat) {
    if (!widget.enabled || widget.isLoading) return;

    if (seat.status != SeatStatus.available &&
        !_selectedIds.contains(seat.id)) {
      return;
    }

    setState(() {
      if (_selectedIds.contains(seat.id)) {
        _selectedIds.remove(seat.id);
      } else {
        if (_selectedIds.length >= _selectionLimit) {
          _showMessage('You can select a maximum of $_selectionLimit seats.');
          return;
        }
        _selectedIds.add(seat.id);
      }
    });

    widget.onSeatTap?.call(seat);
    widget.onSelectionChanged(_getSelectedSeats());
  }

  List<Seat> _getSelectedSeats() {
    return _sortedSeats
        .where((seat) => _selectedIds.contains(seat.id))
        .map((seat) => seat.copyWith(status: SeatStatus.selected))
        .toList(growable: false);
  }

  void clearSelection() {
    if (!mounted) return;

    setState(() {
      _selectedIds.clear();
    });

    widget.onSelectionChanged(const []);
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  // ---------------------------------------------------------------------------
  // Seat status styling
  // ---------------------------------------------------------------------------

  SeatStatus _effectiveStatus(Seat seat) {
    if (_selectedIds.contains(seat.id)) {
      return SeatStatus.selected;
    }
    return seat.status;
  }

  Color _statusColor(BuildContext context, SeatStatus status) {
    final colors = Theme.of(context).colorScheme;
    switch (status) {
      case SeatStatus.available:
        return Colors.white;
      case SeatStatus.selected:
        return colors.primary;
      case SeatStatus.reserved:
        return Colors.orange.shade100;
      case SeatStatus.booked:
        return colors.error;
      case SeatStatus.blocked:
        return colors.surfaceContainerHighest;
      case SeatStatus.locked:
        return Colors.blueGrey.shade200;
      case SeatStatus.maintenance:
        return Colors.grey.shade300;
    }
  }

  Color _statusForeground(BuildContext context, SeatStatus status) {
    final colors = Theme.of(context).colorScheme;
    switch (status) {
      case SeatStatus.available:
        return colors.primary;
      case SeatStatus.selected:
        return colors.onPrimary;
      case SeatStatus.reserved:
        return Colors.deepOrange.shade900;
      case SeatStatus.booked:
        return Colors.white;
      case SeatStatus.blocked:
        return colors.onSurfaceVariant;
      case SeatStatus.locked:
        return Colors.blueGrey.shade900;
      case SeatStatus.maintenance:
        return Colors.grey.shade800;
    }
  }

  Color _statusBorder(BuildContext context, SeatStatus status) {
    final colors = Theme.of(context).colorScheme;
    switch (status) {
      case SeatStatus.available:
        return colors.primary.withValues(alpha: 0.65);
      case SeatStatus.selected:
        return colors.primary;
      case SeatStatus.reserved:
        return Colors.orange.shade700;
      case SeatStatus.booked:
        return colors.error;
      case SeatStatus.blocked:
        return colors.outlineVariant;
      case SeatStatus.locked:
        return Colors.blueGrey.shade400;
      case SeatStatus.maintenance:
        return Colors.grey.shade500;
    }
  }

  String _statusLabel(SeatStatus status) {
    switch (status) {
      case SeatStatus.available:
        return 'Available';
      case SeatStatus.selected:
        return 'Selected';
      case SeatStatus.reserved:
        return 'Reserved';
      case SeatStatus.booked:
        return 'Booked';
      case SeatStatus.blocked:
        return 'Blocked';
      case SeatStatus.locked:
        return 'Locked';
      case SeatStatus.maintenance:
        return 'Maintenance';
    }
  }

  IconData _statusIcon(SeatStatus status) {
    switch (status) {
      case SeatStatus.available:
        return Icons.event_seat_rounded;
      case SeatStatus.selected:
        return Icons.check_circle_rounded;
      case SeatStatus.reserved:
        return Icons.schedule_rounded;
      case SeatStatus.booked:
        return Icons.person_rounded;
      case SeatStatus.blocked:
        return Icons.block_rounded;
      case SeatStatus.locked:
        return Icons.lock_rounded;
      case SeatStatus.maintenance:
        return Icons.build_circle_outlined;
    }
  }

  // ---------------------------------------------------------------------------
  // Main widget
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (widget.isLoading) {
      return _buildLoading(context);
    }

    if (_sortedSeats.isEmpty) {
      return _buildEmptyState(context);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(context),
        const SizedBox(height: 18),
        if (widget.showDriver) ...[
          _buildDriverSection(context),
          const SizedBox(height: 20),
        ],
        _buildSeatLayout(context),
        if (widget.showLegend) ...[
          const SizedBox(height: 22),
          _buildLegend(context),
        ],
        if (widget.showFareSummary) ...[
          const SizedBox(height: 20),
          _buildSelectionSummary(context),
        ],
        if (!widget.enabled) ...[
          const SizedBox(height: 10),
          Text(
            'Seat selection is currently disabled.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Header & driver section
  // ---------------------------------------------------------------------------

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final availableCount = _sortedSeats
        .where((seat) => seat.status == SeatStatus.available)
        .length;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose Your Seats',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$availableCount of ${_sortedSeats.length} seats available',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '${_selectedIds.length}/$_selectionLimit selected',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDriverSection(BuildContext context) {
    final theme = Theme.of(context);

    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        width: 100,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          children: [
            Icon(
              Icons.directions_car_rounded,
              color: theme.colorScheme.onSurfaceVariant,
              size: 25,
            ),
            const SizedBox(height: 4),
            Text(
              'DRIVER',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Natural coach seat layout
  // ---------------------------------------------------------------------------

  Map<int, List<Seat>> _groupSeatsByRow() {
    final rows = <int, List<Seat>>{};
    final hasParsedRows = _sortedSeats.any((s) => s.parsedRowNumber < 9999);

    for (var index = 0; index < _sortedSeats.length; index++) {
      final seat = _sortedSeats[index];
      final rowKey = hasParsedRows
          ? seat.parsedRowNumber
          : (index ~/ _effectiveColumns) + 1;
      rows.putIfAbsent(rowKey, () => []).add(seat);
    }

    final sortedKeys = rows.keys.toList()..sort();
    for (final key in sortedKeys) {
      rows[key]!.sort((a, b) => a.compareTo(b));
    }

    return {for (final key in sortedKeys) key: rows[key]!};
  }

  Widget _buildSeatLayout(BuildContext context) {
    final groupedRows = _groupSeatsByRow();
    final rowNumbers = groupedRows.keys.toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.arrow_downward_rounded,
                size: 15,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Text(
                'FRONT OF BUS',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          for (var index = 0; index < rowNumbers.length; index++) ...[
            _buildSeatRow(
              context,
              rowNumbers[index],
              groupedRows[rowNumbers[index]]!,
            ),
            if (index != rowNumbers.length - 1) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _buildSeatRow(BuildContext context, int rowNumber, List<Seat> seats) {
    final theme = Theme.of(context);

    return Row(
      children: [
        SizedBox(
          width: 24,
          child: Text(
            '$rowNumber',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: _seatSpacing,
            runSpacing: _seatSpacing,
            children: [
              for (final seat in seats) _buildSeatButton(context, seat),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Individual seat button
  // ---------------------------------------------------------------------------

  Widget _buildSeatButton(BuildContext context, Seat seat) {
    final theme = Theme.of(context);
    final status = _effectiveStatus(seat);
    final background = _statusColor(context, status);
    final foreground = _statusForeground(context, status);
    final border = _statusBorder(context, status);
    final fare = _seatFare(seat);

    final isInteractive =
        widget.enabled &&
        !widget.isLoading &&
        (status == SeatStatus.available || status == SeatStatus.selected);

    return Tooltip(
      message:
          '${seat.displayName} • ${_statusLabel(status)}'
          '${fare > 0 ? ' • ${seat.currency} ${fare.toStringAsFixed(2)}' : ''}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: isInteractive ? () => _toggleSeat(seat) : null,
          borderRadius: BorderRadius.circular(11),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeInOut,
            width: _seatSize,
            height: _seatSize,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: border,
                width: status == SeatStatus.selected ? 2 : 1,
              ),
              boxShadow: status == SeatStatus.selected
                  ? [
                      BoxShadow(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.20,
                        ),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(_statusIcon(status), color: foreground, size: 18),
                const SizedBox(height: 3),
                Text(
                  seat.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w800,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Legend & summary
  // ---------------------------------------------------------------------------

  Widget _buildLegend(BuildContext context) {
    const statuses = <SeatStatus>[
      SeatStatus.available,
      SeatStatus.selected,
      SeatStatus.reserved,
      SeatStatus.booked,
      SeatStatus.blocked,
      SeatStatus.locked,
      SeatStatus.maintenance,
    ];

    return Wrap(
      spacing: 15,
      runSpacing: 12,
      children: [
        for (final status in statuses) _buildLegendItem(context, status),
      ],
    );
  }

  Widget _buildLegendItem(BuildContext context, SeatStatus status) {
    final theme = Theme.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 13,
          height: 13,
          decoration: BoxDecoration(
            color: _statusColor(context, status),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: _statusBorder(context, status)),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          _statusLabel(status),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildSelectionSummary(BuildContext context) {
    final theme = Theme.of(context);
    final selectedSeats = _getSelectedSeats();
    final totalFare = selectedSeats.fold<double>(
      0,
      (total, seat) => total + _seatFare(seat),
    );

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.20),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.event_seat_rounded, color: theme.colorScheme.primary),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Selected Seats',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${selectedSeats.length}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (selectedSeats.isEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'No seats selected yet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final seat in selectedSeats)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(seat.displayName),
                      backgroundColor: theme.colorScheme.surface,
                      side: BorderSide(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.30,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const Divider(height: 22),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Estimated total fare',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '$currencyLabel ${totalFare.toStringAsFixed(2)}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          if (_selectedIds.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: widget.enabled && !widget.isLoading
                    ? clearSelection
                    : null,
                icon: const Icon(Icons.close_rounded, size: 17),
                label: const Text('Clear selection'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String get currencyLabel {
    final selected = _getSelectedSeats();
    if (selected.isNotEmpty) {
      return selected.first.currency;
    }
    return widget.currency;
  }

  // ---------------------------------------------------------------------------
  // Loading & empty states
  // ---------------------------------------------------------------------------

  Widget _buildLoading(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(35),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: theme.colorScheme.primary),
            const SizedBox(height: 15),
            Text(
              'Loading seat availability...',
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(30),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.event_seat_outlined,
            size: 45,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'No seats available',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Seat information is currently unavailable.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
