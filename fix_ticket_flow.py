
from pathlib import Path

ROOT = Path("mobile/lib/screens")

def replace_between(path, start_marker, end_marker, replacement):
    file = ROOT / path
    source = file.read_text(encoding="utf-8")

    start = source.find(start_marker)
    if start < 0:
        raise RuntimeError(f"Start marker not found: {path}")

    end = source.find(end_marker, start + len(start_marker))
    if end < 0:
        raise RuntimeError(f"End marker not found: {path}")

    updated = source[:start] + replacement + source[end:]
    file.write_text(updated, encoding="utf-8")
    print(f"UPDATED: {file}")

# 1. Pass ApiClient into PaymentMethodScreen.
path = ROOT / "passenger_booking_screen.dart"
source = path.read_text(encoding="utf-8")

old = "paymentService: PaymentService(apiClient: client),"
new = (
    "paymentService: PaymentService(apiClient: client),\n"
    "            apiClient: client,"
)

if "apiClient: client," not in source:
    if source.count(old) != 1:
        raise RuntimeError("Could not safely locate PaymentMethodScreen constructor.")
    source = source.replace(old, new, 1)
    path.write_text(source, encoding="utf-8")
    print(f"UPDATED: {path}")
else:
    print("SKIPPED: ApiClient already passed.")

# 2. Do not treat failed backend ticket validation as success.
replace_between(
    "payment_flow_screens.dart",
    "  Future<SmartTripTicket> _validateAndStartTripOnBackend(",
    "  void _navigateToConfirmedTicket(",
    """  Future<SmartTripTicket> _validateAndStartTripOnBackend(
    SmartTripTicket ticket,
  ) async {
    final ApiClient? client = widget.apiClient;

    if (client == null) {
      throw StateError('ApiClient is not configured.');
    }

    if (ticket.id.trim().isEmpty ||
        ticket.ticketNumber.trim().isEmpty) {
      throw StateError('The ticket does not contain a valid server ID and number.');
    }

    final String qrPayload = jsonEncode(<String, dynamic>{
      'ticket_id': ticket.id,
      'ticket_number': ticket.ticketNumber,
      'booking_reference': ticket.bookingReference,
      'seat_number': ticket.seatNumber,
    });

    await client.post<dynamic>(
      '/tickets/validate',
      data: <String, dynamic>{
        'ticket_id': ticket.id,
        'ticket_number': ticket.ticketNumber,
        'qr_payload': qrPayload,
        'booking_id': ticket.bookingId ?? widget.bookingId,
        'booking_reference': ticket.bookingReference,
      },
    );

    return ticket.copyWith(status: 'used');
  }

"""
)

# 3. Load the real ticket from the backend instead of creating TKT placeholders.
replace_between(
    "payment_flow_screens.dart",
    "  void _navigateToConfirmedTicket(",
    "  @override\n  Widget build(",
    """  Future<void> _navigateToConfirmedTicket({
    required PaymentTransaction transaction,
    required String txRef,
  }) async {
    try {
      final ApiClient? client = widget.apiClient;

      if (client == null) {
        throw StateError('ApiClient is not configured.');
      }

      dynamic response = await client.get<dynamic>(
        '/tickets',
        queryParameters: <String, dynamic>{
          'page': 1,
          'page_size': 100,
        },
      );

      if (response is String) {
        response = jsonDecode(response);
      }

      dynamic result = response;
      if (result is Map && result['data'] is Map) {
        result = result['data'];
      }

      List<dynamic> items = <dynamic>[];
      if (result is Map && result['items'] is List) {
        items = result['items'] as List<dynamic>;
      } else if (result is List) {
        items = result;
      }

      SmartTripTicket? issuedTicket;

      for (final dynamic item in items) {
        if (item is! Map) continue;

        final Map<String, dynamic> data =
            Map<String, dynamic>.from(item);

        if (data['booking_id']?.toString() == widget.bookingId) {
          issuedTicket = SmartTripTicket.fromJson(data);
          break;
        }
      }

      if (issuedTicket == null) {
        throw StateError(
          'Payment completed, but no real ticket was found for this booking. '
          'Refresh tickets or contact support.',
        );
      }

      if (issuedTicket.id.isEmpty || issuedTicket.ticketNumber.isEmpty) {
        throw StateError('The server returned an incomplete ticket.');
      }

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TicketsScreen(
            ticketLoader: () async => <SmartTripTicket>[issuedTicket!],
            onStartTrip: _validateAndStartTripOnBackend,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not load the real ticket: $error'),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

"""
)

# 4. Fix the separate PaymentScreen flow too.
replace_between(
    "payment_screen.dart",
    "  void _navigateToTickets(",
    "  @override\n  Widget build(",
    """  Future<void> _navigateToTickets(
    PaymentResult result,
    AppLocalizations? l10n,
  ) async {
    try {
      final dynamic client = AppServices.instance.apiClient;

      dynamic response = await client.get<dynamic>(
        '/tickets',
        queryParameters: <String, dynamic>{
          'page': 1,
          'page_size': 100,
        },
      );

      if (response is String) {
        response = jsonDecode(response);
      }

      dynamic resultData = response;
      if (resultData is Map && resultData['data'] is Map) {
        resultData = resultData['data'];
      }

      List<dynamic> items = <dynamic>[];
      if (resultData is Map && resultData['items'] is List) {
        items = resultData['items'] as List<dynamic>;
      } else if (resultData is List) {
        items = resultData;
      }

      SmartTripTicket? issuedTicket;

      for (final dynamic item in items) {
        if (item is! Map) continue;

        final Map<String, dynamic> data =
            Map<String, dynamic>.from(item);

        if (data['booking_id']?.toString() == widget.bookingId) {
          issuedTicket = SmartTripTicket.fromJson(data);
          break;
        }
      }

      if (issuedTicket == null ||
          issuedTicket.id.isEmpty ||
          issuedTicket.ticketNumber.isEmpty) {
        throw StateError(
          'The real ticket for this booking was not found.',
        );
      }

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TicketsScreen(
            ticketLoader: () async => <SmartTripTicket>[issuedTicket!],
            onStartTrip: widget.onStartTrip,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not load the real ticket: $error'),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

"""
)

print("\nTicket flow patch completed.")

python fix_ticket_flow.py
cd /d "C:\src\SmartTrip Ethiopia\mobile"

dart format lib/screens/passenger_booking_screen.dart lib/screens/payment_flow_screens.dart lib/screens/payment_screen.dart

flutter analyze
