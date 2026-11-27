import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../services/payment_service.dart';
import 'payment_flow_screens.dart';

@immutable
class PassengerBookingPayload {
  const PassengerBookingPayload({
    required this.fullName,
    required this.phoneNumber,
    this.email,
  });

  final String fullName;
  final String phoneNumber;
  final String? email;
}

@immutable
class BookingSubmissionResult {
  const BookingSubmissionResult({
    required this.bookingId,
    required this.bookingReference,
    required this.totalAmount,
    this.currency = 'ETB',
    this.status = 'PENDING_PAYMENT',
  });

  final String bookingId;
  final String bookingReference;
  final double totalAmount;
  final String currency;
  final String status;

  bool get isPendingPayment {
    final normalized = status.trim().toUpperCase().replaceAll('-', '_');
    return normalized.contains('PENDING') || normalized.contains('UNPAID');
  }
}

class PassengerBookingScreen extends StatefulWidget {
  const PassengerBookingScreen({
    super.key,
    required this.farePerSeat,
    required this.selectedSeatCount,
    this.serviceFee = 0.0,
    this.apiClient,
    this.routeTitle,
    this.seatLabel,
    this.onReserveSeats,
    this.onSubmitBooking,
    this.onDone,
  });

  final double farePerSeat;
  final int selectedSeatCount;
  final double serviceFee;
  final ApiClient? apiClient;
  final String? routeTitle;
  final String? seatLabel;
  final Future<void> Function(PassengerBookingPayload payload)? onReserveSeats;
  final Future<BookingSubmissionResult?> Function(
    PassengerBookingPayload payload,
  )?
  onSubmitBooking;
  final VoidCallback? onDone;

  @override
  State<PassengerBookingScreen> createState() => _PassengerBookingScreenState();
}

class _PassengerBookingScreenState extends State<PassengerBookingScreen> {
  static const int _maxNameLength = 120;
  static const int _maxPhoneLength = 13; // +251912345678

  static final RegExp _digitRegex = RegExp(r'\d');
  static final RegExp _nameFilterRegex = RegExp(r'[A-Za-z\u1200-\u137F ]');
  static final RegExp _nameFormatRegex = RegExp(
    r'^[A-Za-z\u1200-\u137F]+(?: [A-Za-z\u1200-\u137F]+)*$',
  );
  static final RegExp _phoneFilterRegex = RegExp(r'[0-9+]');
  static final RegExp _ethiopianPhoneRegex = RegExp(r'^(?:\+251|0)[79]\d{8}$');
  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();

  bool _isSubmitting = false;
  bool _isNavigatingToPayment = false;
  String? _errorMessage;
  BookingSubmissionResult? _confirmedBooking;

  double get _subtotal => widget.farePerSeat * widget.selectedSeatCount;
  double get _estimatedTotal => _subtotal + widget.serviceFee;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  String _normalizeName(String raw) {
    return raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  String _normalizePhone(String raw) {
    return raw.trim().replaceAll(RegExp(r'[\s\-()]'), '');
  }

  String? _validateFullName(String? value) {
    final rawTrimmed = (value ?? '').trim();
    if (rawTrimmed.isEmpty) {
      return 'Passenger full name is required.';
    }
    if (_digitRegex.hasMatch(rawTrimmed)) {
      return 'Numbers are not allowed in passenger full name.';
    }
    final normalized = _normalizeName(rawTrimmed);
    if (normalized.length < 2) {
      return 'Enter a valid passenger full name (at least 2 letters).';
    }
    if (!_nameFormatRegex.hasMatch(normalized)) {
      return 'Use letters only without extra spaces or symbols.';
    }
    return null;
  }

  String? _validateEthiopianPhone(String? value) {
    final normalized = _normalizePhone(value ?? '');
    if (!_ethiopianPhoneRegex.hasMatch(normalized)) {
      return 'Enter a valid Ethiopian number (09... / 07... / +251...).';
    }
    return null;
  }

  String? _validateOptionalEmail(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) return null;
    if (!_emailRegex.hasMatch(trimmed)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  Map<String, dynamic> _extractResponseMap(dynamic rawResponse) {
    if (rawResponse is Map) {
      return Map<String, dynamic>.from(rawResponse);
    }
    if (rawResponse != null) {
      try {
        final dynamic data = (rawResponse as dynamic).data;
        if (data is Map) {
          return Map<String, dynamic>.from(data);
        }
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  Future<void> _submit() async {
    if (_isSubmitting || _confirmedBooking != null) return;

    FocusScope.of(context).unfocus();
    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    final emailRaw = _emailController.text.trim();
    final payload = PassengerBookingPayload(
      fullName: _normalizeName(_nameController.text),
      phoneNumber: _normalizePhone(_phoneController.text),
      email: emailRaw.isEmpty ? null : emailRaw,
    );

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      if (widget.onSubmitBooking != null) {
        final result = await widget.onSubmitBooking!(payload);
        if (!mounted) return;
        if (result != null) {
          setState(() => _confirmedBooking = result);
        } else {
          setState(() {
            _errorMessage =
                'Booking submission did not return confirmation details.';
          });
        }
        return;
      }

      if (widget.onReserveSeats != null) {
        await widget.onReserveSeats!(payload);
        if (!mounted) return;
        final stamp = DateTime.now().millisecondsSinceEpoch;
        setState(() {
          _confirmedBooking = BookingSubmissionResult(
            bookingId: 'RESERVED-$stamp',
            bookingReference: 'ST-$stamp',
            totalAmount: _estimatedTotal,
            currency: 'ETB',
            status: 'PENDING_PAYMENT',
          );
        });
        return;
      }

      final client = widget.apiClient;
      if (client == null) {
        setState(() {
          _errorMessage = 'No booking submit handler or ApiClient configured.';
        });
        return;
      }

      final response = await client.post(
        '/bookings',
        data: {
          'passenger_name': payload.fullName,
          'passenger_phone': payload.phoneNumber,
          if (payload.email != null) 'passenger_email': payload.email,
          'seat_count': widget.selectedSeatCount,
          'fare_per_seat': widget.farePerSeat,
          'service_fee': widget.serviceFee,
        },
      );

      final bodyMap = _extractResponseMap(response);
      final rawData = bodyMap['data'] is Map
          ? Map<String, dynamic>.from(bodyMap['data'] as Map)
          : bodyMap;

      final bookingId = (rawData['id'] ?? rawData['booking_id'] ?? '')
          .toString()
          .trim();
      final reference =
          (rawData['reference'] ?? rawData['booking_reference'] ?? bookingId)
              .toString()
              .trim();
      final amountRaw =
          rawData['total_amount'] ??
          rawData['estimated_total'] ??
          _estimatedTotal;
      final amount = amountRaw is num
          ? amountRaw.toDouble()
          : double.tryParse(amountRaw.toString()) ?? _estimatedTotal;
      final currency = (rawData['currency'] ?? 'ETB').toString().trim();
      final status = (rawData['status'] ?? 'PENDING_PAYMENT').toString().trim();

      if (!mounted) return;
      if (bookingId.isEmpty) {
        setState(() {
          _errorMessage = 'Booking created, but no booking ID was returned.';
        });
        return;
      }

      setState(() {
        _confirmedBooking = BookingSubmissionResult(
          bookingId: bookingId,
          bookingReference: reference.isEmpty ? bookingId : reference,
          totalAmount: amount,
          currency: currency.isEmpty ? 'ETB' : currency,
          status: status.isEmpty ? 'PENDING_PAYMENT' : status,
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _openPaymentScreen(BookingSubmissionResult booking) async {
    if (_isNavigatingToPayment) return;

    final client = widget.apiClient;
    if (client == null) {
      setState(() {
        _errorMessage =
            'ApiClient is not configured for PassengerBookingScreen.';
      });
      return;
    }

    final passengerName = _normalizeName(_nameController.text);

    setState(() {
      _isNavigatingToPayment = true;
      _errorMessage = null;
    });

    try {
      final paymentCompleted = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => PaymentMethodScreen(
            paymentService: PaymentService(apiClient: client),
            bookingId: booking.bookingId,
            bookingReference: booking.bookingReference,
            amount: booking.totalAmount,
            currency: booking.currency,
            passengerName: passengerName.isEmpty ? null : passengerName,
            routeTitle: widget.routeTitle,
            seatLabel: widget.seatLabel,
          ),
        ),
      );

      if (!mounted) return;
      if (paymentCompleted == true) {
        _handleDone();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) {
        setState(() => _isNavigatingToPayment = false);
      }
    }
  }

  void _handleDone() {
    if (!mounted) return;
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _copyReference(String reference) async {
    await Clipboard.setData(ClipboardData(text: reference));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Copied reference: $reference'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final booking = _confirmedBooking;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Passenger Booking'),
        centerTitle: false,
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: booking != null
              ? _buildBookingConfirmedView(
                  context,
                  booking,
                  key: const ValueKey('confirmed_view'),
                )
              : _buildPassengerFormView(
                  context,
                  key: const ValueKey('form_view'),
                ),
        ),
      ),
    );
  }

  Widget _buildPassengerFormView(BuildContext context, {Key? key}) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: ListView(
        key: key,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Text(
            'Passenger information',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Enter the details of the person travelling.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (widget.routeTitle != null || widget.seatLabel != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.routeTitle != null &&
                    widget.routeTitle!.trim().isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.route_outlined, size: 18),
                    label: Text(widget.routeTitle!),
                  ),
                if (widget.seatLabel != null &&
                    widget.seatLabel!.trim().isNotEmpty)
                  Chip(
                    avatar: const Icon(Icons.event_seat_outlined, size: 18),
                    label: Text('Seat: ${widget.seatLabel!}'),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          TextFormField(
            controller: _nameController,
            maxLength: _maxNameLength,
            keyboardType: TextInputType.name,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [
              FilteringTextInputFormatter.allow(_nameFilterRegex),
            ],
            decoration: InputDecoration(
              labelText: 'Passenger full name *',
              hintText: 'e.g. Abebe Kebede',
              prefixIcon: const Icon(Icons.person_outline_rounded),
              filled: true,
              fillColor: colorScheme.surfaceContainerLowest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            validator: _validateFullName,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _phoneController,
            maxLength: _maxPhoneLength,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            inputFormatters: [
              FilteringTextInputFormatter.allow(_phoneFilterRegex),
            ],
            decoration: InputDecoration(
              labelText: 'Passenger phone number *',
              hintText: '0912345678 or +251912345678',
              helperText: 'Used for booking updates and assistance.',
              prefixIcon: const Icon(Icons.phone_outlined),
              filled: true,
              fillColor: colorScheme.surfaceContainerLowest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            validator: _validateEthiopianPhone,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Email address (optional)',
              prefixIcon: const Icon(Icons.email_outlined),
              filled: true,
              fillColor: colorScheme.surfaceContainerLowest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            validator: _validateOptionalEmail,
          ),
          const SizedBox(height: 22),
          Card(
            elevation: 0,
            color: colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _SummaryRow(
                    label: 'Fare per seat',
                    value: '${widget.farePerSeat.toStringAsFixed(2)} ETB',
                  ),
                  const SizedBox(height: 10),
                  _SummaryRow(
                    label: 'Number of seats',
                    value: '${widget.selectedSeatCount}',
                  ),
                  const SizedBox(height: 10),
                  _SummaryRow(
                    label: 'Subtotal',
                    value: '${_subtotal.toStringAsFixed(2)} ETB',
                  ),
                  const SizedBox(height: 10),
                  _SummaryRow(
                    label: 'Service fee',
                    value: '${widget.serviceFee.toStringAsFixed(2)} ETB',
                  ),
                  const Divider(height: 24),
                  _SummaryRow(
                    label: 'Estimated total',
                    value: '${_estimatedTotal.toStringAsFixed(2)} ETB',
                    isBold: true,
                  ),
                ],
              ),
            ),
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: colorScheme.onErrorContainer,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(color: colorScheme.onErrorContainer),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          SizedBox(
            height: 52,
            width: double.infinity,
            child: FilledButton(
              onPressed: _isSubmitting ? null : _submit,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _isSubmitting
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: colorScheme.onPrimary,
                      ),
                    )
                  : const Text(
                      'Reserve seats',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBookingConfirmedView(
    BuildContext context,
    BookingSubmissionResult booking, {
    Key? key,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final formattedTotal =
        '${booking.totalAmount.toStringAsFixed(2)} ${booking.currency}';

    return ListView(
      key: key,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: const Color(0xFF1B5E20).withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.check_circle_rounded,
            color: Color(0xFF1B5E20),
            size: 48,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Booking request submitted',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Complete payment via Telebirr, CBE Birr, Card, or Bank to issue your digital QR ticket.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        Card(
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colorScheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _SummaryRow(label: 'Booking ID', value: booking.bookingId),
                const Divider(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Reference',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    Flexible(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _copyReference(booking.bookingReference),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  booking.bookingReference,
                                  textAlign: TextAlign.end,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.copy_rounded,
                                size: 16,
                                color: colorScheme.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Status', style: theme.textTheme.bodyMedium),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: booking.isPendingPayment
                            ? colorScheme.tertiaryContainer
                            : colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        booking.status,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: booking.isPendingPayment
                              ? colorScheme.onTertiaryContainer
                              : colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20),
                _SummaryRow(
                  label: 'Estimated total',
                  value: formattedTotal,
                  isBold: true,
                ),
              ],
            ),
          ),
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _errorMessage!,
              style: TextStyle(color: colorScheme.onErrorContainer),
            ),
          ),
        ],
        const SizedBox(height: 24),
        SizedBox(
          height: 52,
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _isNavigatingToPayment
                ? null
                : () => _openPaymentScreen(booking),
            icon: _isNavigatingToPayment
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colorScheme.onPrimary,
                    ),
                  )
                : const Icon(Icons.payment_rounded),
            label: const Text(
              'Proceed to Payment',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.isBold = false,
  });

  final String label;
  final String value;
  final bool isBold;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
      fontSize: isBold ? 16 : 14,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: style),
        const SizedBox(width: 12),
        Flexible(
          child: Text(value, style: style, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}
