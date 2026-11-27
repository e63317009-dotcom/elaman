import 'package:flutter/material.dart';

/// Displays a production-style, accessible trip card for SmartTrip Ethiopia.
///
/// Key UX & engineering rules:
/// - Never displays raw database UUIDs to end users.
/// - Highlights origin -> destination, operator/bus info, schedule, fare, and seats.
/// - Keeps booking eligibility safe while deferring authoritative checks to backend.
class TripCard extends StatelessWidget {
  const TripCard({
    super.key,
    required this.tripId,
    required this.departureCity,
    required this.destinationCity,
    required this.departureTime,
    required this.travelDate,
    required this.price,
    this.operatorName = 'SmartTrip Partner',
    this.vehicleLabel,
    this.routeLabel,
    this.arrivalTime,
    this.duration,
    this.availableSeats,
    this.currency = 'ETB',
    this.status = TripStatus.scheduled,
    this.onBook,
    this.onTap,
    this.enabled = true,
  });

  /// Internal trip identifier used by navigation/booking callbacks (never rendered).
  final String tripId;

  /// Clean departure city or terminal name.
  final String departureCity;

  /// Clean destination city or terminal name.
  final String destinationCity;

  /// Display-ready departure time, e.g. "08:30 AM".
  final String departureTime;

  /// Display-ready travel date, e.g. "25 Nov 2026".
  final String travelDate;

  /// Trip fare amount in [currency].
  final num price;

  /// Transport company / bus operator name.
  final String operatorName;

  /// Optional bus/vehicle description, e.g. "Intercity Coach A · Bus".
  final String? vehicleLabel;

  /// Optional route description, e.g. "Addis Ababa - Bahir Dar".
  final String? routeLabel;

  /// Optional display-ready arrival time.
  final String? arrivalTime;

  /// Optional display-ready duration, e.g. "10h".
  final String? duration;

  /// Remaining available seats, if supplied.
  final int? availableSeats;

  /// Currency code, defaults to ETB.
  final String currency;

  /// Current trip status.
  final TripStatus status;

  /// Optional callback when user taps "Book now".
  final VoidCallback? onBook;

  /// Optional callback when user taps the card body.
  final VoidCallback? onTap;

  /// Disables interactive controls when false.
  final bool enabled;

  static final RegExp _uuidLike = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static String? _cleanText(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty || _uuidLike.hasMatch(trimmed)) return null;
    if (trimmed.length >= 16 &&
        trimmed.contains('-') &&
        trimmed.replaceAll(RegExp(r'[0-9a-fA-F-]'), '').isEmpty) {
      return null;
    }
    return trimmed;
  }

  String get _safeOrigin => _cleanText(departureCity) ?? 'Origin';

  String get _safeDestination => _cleanText(destinationCity) ?? 'Destination';

  String get _safeOperator => _cleanText(operatorName) ?? 'SmartTrip Partner';

  String? get _safeVehicle => _cleanText(vehicleLabel);

  String? get _safeRoute => _cleanText(routeLabel);

  bool get _hasSeats => availableSeats == null || availableSeats! > 0;

  bool get _isLowSeats =>
      availableSeats != null && availableSeats! > 0 && availableSeats! <= 5;

  bool get _canBook =>
      enabled && status == TripStatus.scheduled && _hasSeats && onBook != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: _accessibilityLabel,
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        elevation: 0,
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.85),
          ),
        ),
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context),
                const SizedBox(height: 16),
                _buildRouteTimeline(context),
                const SizedBox(height: 14),
                Divider(
                  height: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.7),
                ),
                const SizedBox(height: 12),
                _buildMetaChips(context),
                const SizedBox(height: 14),
                _buildFooter(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _accessibilityLabel {
    final seatText = availableSeats == null
        ? ''
        : ', $availableSeats seats available';
    return 'Trip from $_safeOrigin to $_safeDestination by $_safeOperator. '
        'Departure $departureTime on $travelDate. '
        'Fare $price $currency. '
        'Status ${status.label}$seatText.';
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = _safeVehicle ?? _safeRoute ?? 'Intercity Transport';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.directions_bus_rounded,
            color: colors.onPrimaryContainer,
            size: 24,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _safeOperator,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _buildStatusBadge(context),
      ],
    );
  }

  Widget _buildStatusBadge(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final (Color bg, Color fg) = switch (status) {
      TripStatus.scheduled => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
      TripStatus.fullyBooked => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      TripStatus.cancelled => (colors.errorContainer, colors.onErrorContainer),
      TripStatus.completed => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildRouteTimeline(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cleanArr = _cleanText(arrivalTime);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            children: [
              Icon(Icons.radio_button_checked, color: colors.primary, size: 18),
              Container(
                width: 2,
                height: 30,
                margin: const EdgeInsets.symmetric(vertical: 3),
                color: colors.outlineVariant,
              ),
              Icon(Icons.location_on_rounded, color: colors.tertiary, size: 19),
            ],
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
                      _safeOrigin,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    departureTime,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _safeDestination,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (cleanArr != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      cleanArr,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMetaChips(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cleanDuration = _cleanText(duration);

    final chips = <Widget>[
      _metaItem(context, icon: Icons.calendar_today_rounded, text: travelDate),
      if (cleanDuration != null)
        _metaItem(context, icon: Icons.schedule_rounded, text: cleanDuration),
      if (availableSeats != null)
        _metaItem(
          context,
          icon: Icons.event_seat_rounded,
          text: availableSeats! > 0 ? '$availableSeats seats left' : 'Sold out',
          color: availableSeats! <= 0
              ? colors.error
              : _isLowSeats
              ? colors.tertiary
              : colors.onSurfaceVariant,
          bold: availableSeats! <= 0 || _isLowSeats,
        ),
    ];

    return Wrap(spacing: 16, runSpacing: 8, children: chips);
  }

  Widget _metaItem(
    BuildContext context, {
    required IconData icon,
    required String text,
    Color? color,
    bool bold = false,
  }) {
    final theme = Theme.of(context);
    final effectiveColor = color ?? theme.colorScheme.onSurfaceVariant;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: effectiveColor),
        const SizedBox(width: 5),
        Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: effectiveColor,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final formattedPrice = price.toStringAsFixed(2);
    final cleanCurrency = _cleanText(currency) ?? 'ETB';

    final buttonLabel = switch (status) {
      TripStatus.cancelled => 'Cancelled',
      TripStatus.completed => 'Completed',
      TripStatus.fullyBooked => 'Fully booked',
      TripStatus.scheduled => !_hasSeats ? 'Fully booked' : 'Book now',
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Fare per seat',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$cleanCurrency $formattedPrice',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (onBook != null)
          FilledButton(
            onPressed: _canBook ? onBook : null,
            child: Text(buttonLabel),
          ),
      ],
    );
  }
}

/// UI representation of a trip's current lifecycle status.
enum TripStatus {
  scheduled('Scheduled'),
  fullyBooked('Fully booked'),
  cancelled('Cancelled'),
  completed('Completed');

  const TripStatus(this.label);

  final String label;
}
