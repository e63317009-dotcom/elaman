library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_services.dart';
import '../l10n/app_localizations.dart';
import '../main.dart' show AppLanguageController;
import '../widgets/ticket_qr.dart';

typedef TicketLoader = Future<List<SmartTripTicket>> Function();
typedef TripStarter = Future<SmartTripTicket?> Function(SmartTripTicket ticket);

class TicketsScreen extends StatefulWidget {
  const TicketsScreen({super.key, this.ticketLoader, this.onStartTrip});

  /// Loads tickets belonging to the authenticated user.
  ///
  /// Supply a loader connected to the SmartTrip API. When no loader is
  /// provided, the screen displays a configuration state instead of
  /// generating fake ticket information.
  final TicketLoader? ticketLoader;

  /// Optional callback invoked when the user starts a trip from a valid ticket.
  /// If omitted, the screen still updates local trip state and notifies the user.
  final TripStarter? onStartTrip;

  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen> {
  static const Color _primary = Color(0xFF155EEF);
  static const Color _background = Color(0xFFF5F7FB);
  static const Color _textPrimary = Color(0xFF182230);
  static const Color _textSecondary = Color(0xFF667085);
  static const Color _border = Color(0xFFE4E7EC);

  final TextEditingController _searchController = TextEditingController();

  List<SmartTripTicket> _tickets = <SmartTripTicket>[];

  bool _isLoading = false;
  bool _hasLoaded = false;

  bool _hasLoadError = false;
  String _searchQuery = '';
  TicketFilter _selectedFilter = TicketFilter.all;

  int _loadRequestId = 0;

  static String _tr(
    AppLocalizations? l10n, {
    required String en,
    required String am,
    required String om,
    required String ti,
  }) {
    final String code = (l10n?.localeName ?? 'en').toLowerCase();
    if (code.startsWith('am')) return am;
    if (code.startsWith('om')) return om;
    if (code.startsWith('ti')) return ti;
    return en;
  }

  AppLanguageController? _resolveLanguageController() {
    try {
      final Object? candidate =
          (AppServices.instance as dynamic).languageController;
      if (candidate is AppLanguageController) {
        return candidate;
      }
    } catch (_) {
      // Fallback when controller is not exposed on AppServices.instance.
    }
    return null;
  }

  void _selectLanguage(String code) {
    final AppLanguageController? controller = _resolveLanguageController();
    if (controller == null) return;

    final dynamic dyn = controller;
    try {
      dyn.setLanguage(code);
      return;
    } catch (_) {}

    try {
      dyn.setLocale(Locale(code));
    } catch (_) {}
  }

  Widget _buildAppBarLanguageAction(AppLocalizations? l10n) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.translate_rounded, color: _primary),
      tooltip: _tr(l10n, en: 'Language', am: 'ቋንቋ', om: 'Afaan', ti: 'ቋንቋ'),
      onSelected: _selectLanguage,
      itemBuilder: (BuildContext menuContext) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'en', child: Text('English')),
        PopupMenuItem<String>(value: 'am', child: Text('አማርኛ')),
        PopupMenuItem<String>(value: 'om', child: Text('Afaan Oromoo')),
        PopupMenuItem<String>(value: 'ti', child: Text('ትግርኛ')),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _loadTickets();
  }

  @override
  void dispose() {
    // Invalidate pending requests so their responses cannot update this
    // screen after it has been disposed.
    _loadRequestId++;
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadTickets() async {
    final TicketLoader? loader = widget.ticketLoader;

    if (loader == null) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _hasLoaded = true;
        _hasLoadError = false;
        _tickets = <SmartTripTicket>[];
      });

      return;
    }

    final int requestId = ++_loadRequestId;

    setState(() {
      _isLoading = true;
      _hasLoadError = false;
    });

    try {
      final List<SmartTripTicket> response = await loader();

      // Ignore responses from an outdated request.
      if (!mounted || requestId != _loadRequestId) return;

      // Copy the result so that the screen does not depend on a mutable
      // list owned by the service or repository.
      final List<SmartTripTicket> tickets = List<SmartTripTicket>.unmodifiable(
        response,
      );

      setState(() {
        _tickets = tickets;
        _isLoading = false;
        _hasLoaded = true;
        _hasLoadError = false;
      });
    } catch (_) {
      if (!mounted || requestId != _loadRequestId) return;

      final bool hasPreviousTickets = _tickets.isNotEmpty;
      final AppLocalizations? l10n = AppLocalizations.of(context);

      setState(() {
        _isLoading = false;
        _hasLoaded = true;
        _hasLoadError = true;
      });

      // Do not discard already loaded tickets when a refresh fails.
      if (hasPreviousTickets) {
        _showMessage(
          _tr(
            l10n,
            en: 'Could not refresh your tickets. Your previous tickets are still displayed.',
            am: 'ትኬቶችዎን ማደስ አልተቻለም። የቀድሞ ትኬቶችዎ እንደታዩ ናቸው።',
            om: "Tikeetota keessan haaromsuun hin danda'amne. Tikeetonni duraanii ammallee mul'achaa jiru.",
            ti: 'ትኬታትኩም ምሕዳስ ኣይተኻእለን። ናይ ቀደም ትኬታትኩም ከም ዝተራእዩ ኣለዉ።',
          ),
        );
      }
    }
  }

  Future<SmartTripTicket?> _handleStartTrip(SmartTripTicket ticket) async {
    final AppLocalizations? l10n = AppLocalizations.of(context);

    if (ticket.isCancelled || ticket.isExpired || ticket.isUsed) {
      _showMessage(
        _tr(
          l10n,
          en: 'This ticket cannot start a trip.',
          am: 'ይህ ትኬት ጉዞ መጀመር አይችልም።',
          om: "Tikeetiin kun imala jalqabuu hin danda'u.",
          ti: 'እዚ ትኬት ጉዕዞ ክጅምር ኣይክእልን።',
        ),
      );
      return null;
    }

    try {
      SmartTripTicket? updated = ticket;

      if (widget.onStartTrip != null) {
        updated = await widget.onStartTrip!(ticket);
      }

      final SmartTripTicket nextTicket =
          updated ?? ticket.copyWith(status: 'used');

      if (!mounted) return nextTicket;

      setState(() {
        _tickets = List<SmartTripTicket>.unmodifiable(
          _tickets.map((SmartTripTicket item) {
            return item.id == ticket.id ? nextTicket : item;
          }),
        );
      });

      final AppLocalizations? currentL10n = AppLocalizations.of(context);
      _showMessage(
        _tr(
          currentL10n,
          en: 'Trip started for ${ticket.origin} -> ${ticket.destination}.',
          am: 'ጉዞ ለ${ticket.origin} -> ${ticket.destination} ተጀምሯል።',
          om: 'Imalli ${ticket.origin} -> ${ticket.destination} jalqabameera.',
          ti: 'ጉዕዞ ን${ticket.origin} -> ${ticket.destination} ተጀሚሩ።',
        ),
      );
      return nextTicket;
    } catch (_) {
      if (!mounted) return null;
      final AppLocalizations? errorL10n = AppLocalizations.of(context);
      _showMessage(
        _tr(
          errorL10n,
          en: 'Could not start the trip. Please try again.',
          am: 'ጉዞውን መጀመር አልተቻለም። እባክዎ እንደገና ይሞክሩ።',
          om: "Imala jalqabuun hin danda'amne. Maaloo irra deebi'ii yaalaa.",
          ti: 'ጉዕዞ ምጅማር ኣይተኻእለን። በጃኹም ደጊምኩም ፈትኑ።',
        ),
      );
      return null;
    }
  }

  List<SmartTripTicket> get _filteredTickets {
    final String query = _searchQuery.trim().toLowerCase();

    return _tickets
        .where((SmartTripTicket ticket) {
          final bool matchesFilter = switch (_selectedFilter) {
            TicketFilter.all => true,
            TicketFilter.upcoming => ticket.isUpcoming,
            TicketFilter.used => ticket.isUsed,
            TicketFilter.cancelled => ticket.isCancelled,
            TicketFilter.expired => ticket.isExpired,
          };

          final String searchable = <String>[
            ticket.ticketNumber,
            ticket.bookingReference,
            ticket.origin,
            ticket.destination,
            ticket.passengerName ?? '',
            ticket.seatNumber ?? '',
            ticket.operatorName ?? '',
            ticket.status,
          ].join(' ').toLowerCase();

          return matchesFilter && (query.isEmpty || searchable.contains(query));
        })
        .toList(growable: false);
  }

  int _countFor(TicketFilter filter) {
    return _tickets.where((SmartTripTicket ticket) {
      return switch (filter) {
        TicketFilter.all => true,
        TicketFilter.upcoming => ticket.isUpcoming,
        TicketFilter.used => ticket.isUsed,
        TicketFilter.cancelled => ticket.isCancelled,
        TicketFilter.expired => ticket.isExpired,
      };
    }).length;
  }

  void _showMessage(String message) {
    if (!mounted) return;

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _copyText({
    required String value,
    required String successMessage,
  }) async {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: value));

      if (!mounted) return;

      _showMessage(successMessage);
    } catch (_) {
      if (!mounted) return;

      _showMessage(
        _tr(
          l10n,
          en: 'Could not copy the information. Please try again.',
          am: 'መረጃውን መቅዳት አልተቻለም። እባክዎ እንደገና ይሞክሩ።',
          om: "Odeeffannoo garagalchuun hin danda'amne. Maaloo irra deebi'ii yaalaa.",
          ti: 'ሓበሬታ ምቕዳሕ ኣይተኻእለን። በጃኹም ደጊምኩም ፈትኑ።',
        ),
      );
    }
  }

  Future<void> _copyTicketNumber(String ticketNumber) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    return _copyText(
      value: ticketNumber,
      successMessage: _tr(
        l10n,
        en: 'Ticket number copied.',
        am: 'የትኬት ቁጥር ተቀድቷል።',
        om: 'Lakkoofsi tikeetii garagalffameera.',
        ti: 'ቁጽሪ ትኬት ተቐዲሑ።',
      ),
    );
  }

  Future<void> _copyBookingReference(String reference) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    return _copyText(
      value: reference,
      successMessage: _tr(
        l10n,
        en: 'Booking reference copied.',
        am: 'የቦታ ማስያዝ ማጣቀሻ ተቀድቷል።',
        om: 'Wabiin qabiinsaa garagalffameera.',
        ti: 'መወከሲ ምሓዝ ቦታ ተቐዲሑ።',
      ),
    );
  }

  void _clearSearch() {
    _searchController.clear();

    setState(() {
      _searchQuery = '';
    });
  }

  void _clearSearchAndFilter() {
    _searchController.clear();

    setState(() {
      _searchQuery = '';
      _selectedFilter = TicketFilter.all;
    });
  }

  String _buildQrPayload(SmartTripTicket ticket) {
    return jsonEncode(<String, dynamic>{
      'ticket_id': ticket.id,
      'ticket_number': ticket.ticketNumber,
      'booking_reference': ticket.bookingReference,
      'origin': ticket.origin,
      'destination': ticket.destination,
      'seat_number': ticket.seatNumber,
      'status': ticket.status,
    });
  }

  void _showTicketDetails(SmartTripTicket ticket) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        SmartTripTicket currentTicket = ticket;

        return StatefulBuilder(
          builder: (BuildContext innerContext, StateSetter setSheetState) {
            final AppLocalizations? l10n = AppLocalizations.of(innerContext);
            final bool canShowQr = currentTicket.canShowQr;
            final bool canStartTrip = currentTicket.canStartTrip;
            final String qrData = _buildQrPayload(currentTicket);

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.90,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 42,
                        height: 5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFD0D5DD),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 23),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            _tr(
                              l10n,
                              en: 'Ticket details',
                              am: 'የትኬት ዝርዝር',
                              om: "Bal'ina tikeetii",
                              ti: 'ዝርዝር ትኬት',
                            ),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: _textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _StatusBadge(status: currentTicket.status, l10n: l10n),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (canShowQr) ...<Widget>[
                      TicketQr(
                        ticketId: currentTicket.ticketNumber,
                        qrPayload: qrData,
                        canStartTrip: canStartTrip,
                        isTripStarted: currentTicket.isUsed,
                        onActionMessage: _showMessage,
                        onStartTrip: () async {
                          final SmartTripTicket? updated =
                              await _handleStartTrip(currentTicket);
                          if (!innerContext.mounted || updated == null) {
                            return false;
                          }
                          setSheetState(() {
                            currentTicket = updated;
                          });
                          return true;
                        },
                      ),
                      const SizedBox(height: 18),
                    ] else ...<Widget>[
                      _NoticeBox(
                        icon: Icons.qr_code_2_rounded,
                        message: _tr(
                          l10n,
                          en: 'QR code is available once your payment is confirmed and the ticket is valid.',
                          am: 'ክፍያዎ ከተረጋገጠ እና ትኬቱ ህጋዊ ከሆነ በኋላ QR ኮድ ይገኛል።',
                          om: "Kaffaltiin keessan erga mirkanaa'ee fi tikeetiin sirrii ta'ee booda koodiin QR ni argama.",
                          ti: 'ክፍሊትኩም ምስ ተረጋገጸን ትኬት ሕጋዊ ምስ ኮነን ድሕሪኡ QR ኮድ ይርከብ።',
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],
                    _JourneyPanel(ticket: currentTicket, l10n: l10n),
                    const SizedBox(height: 20),
                    Text(
                      _tr(
                        l10n,
                        en: 'Ticket information',
                        am: 'የትኬት መረጃ',
                        om: 'Odeeffannoo tikeetii',
                        ti: 'ሓበሬታ ትኬት',
                      ),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: _textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _DetailRow(
                      label: _tr(
                        l10n,
                        en: 'Ticket number',
                        am: 'የትኬት ቁጥር',
                        om: 'Lakkoofsa tikeetii',
                        ti: 'ቁጽሪ ትኬት',
                      ),
                      value: currentTicket.ticketNumber,
                      trailing: IconButton(
                        tooltip: _tr(
                          l10n,
                          en: 'Copy ticket number',
                          am: 'የትኬት ቁጥር ይቅዱ',
                          om: 'Lakkoofsa tikeetii garagalchi',
                          ti: 'ቁጽሪ ትኬት ቅዳሕ',
                        ),
                        onPressed: () =>
                            _copyTicketNumber(currentTicket.ticketNumber),
                        icon: const Icon(
                          Icons.copy_rounded,
                          size: 19,
                          color: _primary,
                        ),
                      ),
                    ),
                    _DetailRow(
                      label: _tr(
                        l10n,
                        en: 'Booking reference',
                        am: 'የቦታ ማስያዝ ማጣቀሻ',
                        om: 'Wabii qabiinsaa',
                        ti: 'መወከሲ ምሓዝ ቦታ',
                      ),
                      value: currentTicket.bookingReference,
                      trailing: IconButton(
                        tooltip: _tr(
                          l10n,
                          en: 'Copy booking reference',
                          am: 'የቦታ ማስያዝ ማጣቀሻ ይቅዱ',
                          om: 'Wabii qabiinsaa garagalchi',
                          ti: 'መወከሲ ምሓዝ ቦታ ቅዳሕ',
                        ),
                        onPressed: () => _copyBookingReference(
                          currentTicket.bookingReference,
                        ),
                        icon: const Icon(
                          Icons.copy_rounded,
                          size: 19,
                          color: _primary,
                        ),
                      ),
                    ),
                    if (_hasText(currentTicket.passengerName))
                      _DetailRow(
                        label: _tr(
                          l10n,
                          en: 'Passenger',
                          am: 'ተሳፋሪ',
                          om: 'Imaltoota',
                          ti: 'ተጓዓዚ',
                        ),
                        value: currentTicket.passengerName!,
                      ),
                    if (_hasText(currentTicket.seatNumber))
                      _DetailRow(
                        label: _tr(
                          l10n,
                          en: 'Seat',
                          am: 'መቀመጫ',
                          om: 'Teessoo',
                          ti: 'መናበሪ',
                        ),
                        value: currentTicket.seatNumber!,
                      ),
                    if (_hasText(currentTicket.operatorName))
                      _DetailRow(
                        label: _tr(
                          l10n,
                          en: 'Bus operator',
                          am: 'የአውቶቡስ አስተናጋጅ',
                          om: 'Hojjettuu baasii',
                          ti: 'መካየዲ ኣውቶቡስ',
                        ),
                        value: currentTicket.operatorName!,
                      ),
                    _DetailRow(
                      label: _tr(
                        l10n,
                        en: 'Departure',
                        am: 'የመነሻ ሰዓት',
                        om: "Sa'aatii ka'umsaa",
                        ti: 'ሰዓት መበገሲ',
                      ),
                      value: _formatDateTime(currentTicket.departureAt),
                    ),
                    if (currentTicket.arrivalAt != null)
                      _DetailRow(
                        label: _tr(
                          l10n,
                          en: 'Arrival',
                          am: 'የመድረሻ ሰዓት',
                          om: "Sa'aatii gahumsaa",
                          ti: 'ሰዓት መበጽሒ',
                        ),
                        value: _formatDateTime(currentTicket.arrivalAt!),
                      ),
                    if (currentTicket.issuedAt != null)
                      _DetailRow(
                        label: _tr(
                          l10n,
                          en: 'Issued',
                          am: 'የተሰጠበት ጊዜ',
                          om: 'Yeroo kenname',
                          ti: 'ዝተዋህበሉ ግዜ',
                        ),
                        value: _formatDateTime(currentTicket.issuedAt!),
                      ),
                    if (currentTicket.fareAmount != null)
                      _DetailRow(
                        label: _tr(
                          l10n,
                          en: 'Fare',
                          am: 'ክፍያ',
                          om: 'Kaffaltii',
                          ti: 'ክፍሊት',
                        ),
                        value: _formatFare(
                          currentTicket.fareAmount!,
                          currentTicket.currency,
                        ),
                      ),
                    const SizedBox(height: 15),
                    _NoticeBox(
                      icon: Icons.shield_outlined,
                      message: _tr(
                        l10n,
                        en: 'Keep your ticket number and booking details secure. Boarding and ticket validation depend on the transport operator and confirmed booking.',
                        am: 'የትኬት ቁጥርዎን እና የቦታ ማስያዝ ዝርዝርዎን በጥንቃቄ ይያዙ። መሳፈር እና የትኬት ማረጋገጥ በትራንስፖርት አስተናጋጁ እና በተረጋገጠ ቦታ ማስያዝ ላይ የተመሰረተ ነው።',
                        om: "Lakkoofsa tikeetiifi bal'ina qabiinsaa keessanii eeggadhaa. Yaabbanniifi mirkaneessi tikeetii hojjettuu geejjibaafi qabiinsa mirkanaa'e irratti hundaa'a.",
                        ti: 'ቁጽሪ ትኬትኩምን ዝርዝር ምሓዝ ቦታኹምን ብጥንቃቐ ሓዙ። ምስፋርን ምርግጋጽ ትኬትን ኣብ መካየዲ ትራንስፖርትን ኣብ ዝተረጋገጸ ምሓዝ ቦታን ይምርኰስ።',
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        style: FilledButton.styleFrom(
                          backgroundColor: _primary,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(51),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          _tr(
                            l10n,
                            en: 'Close details',
                            am: 'ዝርዝር ዝጋ',
                            om: "Bal'ina cufi",
                            ti: 'ዝርዝር ዕጸው',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final double width = MediaQuery.sizeOf(context).width;
    final double horizontalPadding = width < 360 ? 16 : 22;
    final List<SmartTripTicket> results = _filteredTickets;

    final String errorText = _tr(
      l10n,
      en: 'We could not load your tickets. Check your connection and try again.',
      am: 'ትኬቶችዎን መጫን አልተቻለም። ግንኙነትዎን አረጋግጠው እንደገና ይሞክሩ።',
      om: "Tikeetota keessan fe'uun hin danda'amne. Walqunnamtii keessan mirkaneessaa irra deebi'ii yaalaa.",
      ti: 'ትኬታትኩም ምጽዓን ኣይተኻእለን። ርክብኩም ኣረጋጊጽኩም ደጊምኩም ፈትኑ።',
    );

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _tr(
                l10n,
                en: 'My Tickets',
                am: 'የእኔ ትኬቶች',
                om: 'Tikeetota Koo',
                ti: 'ትኬታተይ',
              ),
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: _textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _tr(
                l10n,
                en: 'Your SmartTrip journeys',
                am: 'የእርስዎ የSmartTrip ጉዞዎች',
                om: 'Imala SmartTrip keessanii',
                ti: 'ናትኩም ጉዕዞታት SmartTrip',
              ),
              style: const TextStyle(fontSize: 11, color: _textSecondary),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: _tr(
              l10n,
              en: 'Refresh tickets',
              am: 'ትኬቶችን ያድሱ',
              om: 'Tikeetota haaromsaa',
              ti: 'ትኬታት ኣሐድስ',
            ),
            onPressed: _isLoading ? null : _loadTickets,
            icon: const Icon(Icons.refresh_rounded, color: _primary),
          ),
          IconButton(tooltip: 'Logout', onPressed: () async { await AppServices.instance.logout(); if (!context.mounted) return; Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false); }, icon: const Icon(Icons.logout_rounded, color: Colors.redAccent)),
          _buildAppBarLanguageAction(l10n),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadTickets,
        color: _primary,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  18,
                  horizontalPadding,
                  0,
                ),
                child: _buildHero(l10n),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  20,
                  horizontalPadding,
                  0,
                ),
                child: _buildSummary(l10n),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  22,
                  horizontalPadding,
                  0,
                ),
                child: _buildSearch(l10n),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  22,
                  horizontalPadding,
                  0,
                ),
                child: _buildFilters(l10n),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  22,
                  horizontalPadding,
                  0,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        _tr(
                          l10n,
                          en: 'Your tickets',
                          am: 'የእርስዎ ትኬቶች',
                          om: 'Tikeetota keessanii',
                          ti: 'ናትኩም ትኬታት',
                        ),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: _textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '${results.length} '
                      '${results.length == 1 ? _tr(l10n, en: 'ticket', am: 'ትኬት', om: 'tikeetii', ti: 'ትኬት') : _tr(l10n, en: 'tickets', am: 'ትኬቶች', om: 'tikeetota', ti: 'ትኬታት')}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_isLoading && !_hasLoaded)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _LoadingState(l10n: l10n),
              )
            else if (_hasLoadError && _tickets.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(horizontalPadding),
                  child: _ErrorState(
                    message: errorText,
                    onRetry: _loadTickets,
                    l10n: l10n,
                  ),
                ),
              )
            else if (widget.ticketLoader == null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(horizontalPadding),
                  child: _NotConnectedState(
                    onRefresh: _loadTickets,
                    l10n: l10n,
                  ),
                ),
              )
            else if (results.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    18,
                    horizontalPadding,
                    0,
                  ),
                  child: _EmptyState(
                    hasTickets: _tickets.isNotEmpty,
                    onClear: _clearSearchAndFilter,
                    onRefresh: _loadTickets,
                    l10n: l10n,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  14,
                  horizontalPadding,
                  0,
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((
                    BuildContext context,
                    int index,
                  ) {
                    final SmartTripTicket ticket = results[index];

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _TicketCard(
                        ticket: ticket,
                        l10n: l10n,
                        onTap: () => _showTicketDetails(ticket),
                        onCopy: () => _copyTicketNumber(ticket.ticketNumber),
                      ),
                    );
                  }, childCount: results.length),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  12,
                  horizontalPadding,
                  28,
                ),
                child: _NoticeBox(
                  icon: Icons.info_outline_rounded,
                  message: _tr(
                    l10n,
                    en: 'Only ticket records returned by your connected SmartTrip service are shown.',
                    am: 'የሚታዩት ከተገናኘው የSmartTrip አገልግሎት የተመለሱ የትኬት መዝገቦች ብቻ ናቸው።',
                    om: "Galmee tikeetii tajaajila SmartTrip walqabsiifame irraa deebi'an qofatu mul'ata.",
                    ti: 'ዝርኣዩ ካብ ዝተኣሳሰረ ኣገልግሎት SmartTrip ዝተመልሱ መዝገባት ትኬት ጥራሕ እዮም።',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHero(AppLocalizations? l10n) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFF155EEF), Color(0xFF0E44B8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: _primary.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              Icons.confirmation_number_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _tr(
                    l10n,
                    en: 'Digital travel passes',
                    am: 'ዲጂታል የጉዞ ትኬቶች',
                    om: 'Waraqaa imaltootaa dijitaalaa',
                    ti: 'ዲጂታል ሓለፍቲ ጉዕዞ',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _tr(
                    l10n,
                    en: 'View your boarding QR code, seat details, and trip status in one place.',
                    am: 'የመሳፈሪያ QR ኮድዎን፣ የመቀመጫ ዝርዝርዎን እና የጉዞ ሁኔታዎን በአንድ ቦታ ይመልከቱ።',
                    om: "Koodii QR yaabbannaa, bal'ina teessoofi haala imala keessanii bakka tokkotti ilaalaa.",
                    ti: 'QR ኮድ ምስፋርኩም፡ ዝርዝር መናበሪኹምን ኩነታት ጉዕዞኹምን ኣብ ሓደ ቦታ ርኣዩ።',
                  ),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummary(AppLocalizations? l10n) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _SummaryTile(
            label: _tr(
              l10n,
              en: 'Upcoming',
              am: 'መጪ ጉዞዎች',
              om: 'Imala dhufaa',
              ti: 'ዝመጽእ ጉዕዞ',
            ),
            count: _countFor(TicketFilter.upcoming),
            color: const Color(0xFF155EEF),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryTile(
            label: _tr(
              l10n,
              en: 'Used',
              am: 'የተጠቀሙባቸው',
              om: "Kan itti fayyadamame",
              ti: 'ዝተጠቕሙሉ',
            ),
            count: _countFor(TicketFilter.used),
            color: const Color(0xFF067647),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _SummaryTile(
            label: _tr(
              l10n,
              en: 'Cancelled',
              am: 'የተሰረዙ',
              om: 'Kan haqame',
              ti: 'ዝተሰረዙ',
            ),
            count: _countFor(TicketFilter.cancelled),
            color: const Color(0xFFB42318),
          ),
        ),
      ],
    );
  }

  Widget _buildSearch(AppLocalizations? l10n) {
    return TextField(
      controller: _searchController,
      onChanged: (String value) => setState(() => _searchQuery = value),
      decoration: InputDecoration(
        hintText: _tr(
          l10n,
          en: 'Search ticket number, route, or seat...',
          am: 'የትኬት ቁጥር፣ መስመር ወይም መቀመጫ ይፈልጉ...',
          om: 'Lakkoofsa tikeetii, karaa ykn teessoo barbaadi...',
          ti: 'ቁጽሪ ትኬት፡ መስመር ወይ መናበሪ ድለ...',
        ),
        hintStyle: const TextStyle(fontSize: 13, color: _textSecondary),
        prefixIcon: const Icon(Icons.search_rounded, color: _textSecondary),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: _tr(
                  l10n,
                  en: 'Clear search',
                  am: 'ፍለጋ አጽዳ',
                  om: 'Barbaacha haqi',
                  ti: 'ምድላይ ኣጽሪ',
                ),
                onPressed: _clearSearch,
                icon: const Icon(Icons.close_rounded, color: _textSecondary),
              ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _primary, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildFilters(AppLocalizations? l10n) {
    const List<TicketFilter> filters = <TicketFilter>[
      TicketFilter.all,
      TicketFilter.upcoming,
      TicketFilter.used,
      TicketFilter.cancelled,
      TicketFilter.expired,
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: filters
            .map((TicketFilter filter) {
              final bool selected = _selectedFilter == filter;
              final int count = _countFor(filter);

              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _FilterChipItem(
                  label: _filterLabel(filter, l10n),
                  count: count,
                  selected: selected,
                  onTap: () => setState(() => _selectedFilter = filter),
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }

  String _filterLabel(TicketFilter filter, AppLocalizations? l10n) {
    return switch (filter) {
      TicketFilter.all => _tr(
        l10n,
        en: 'All',
        am: 'ሁሉም',
        om: 'Hunda',
        ti: 'ኩሉ',
      ),
      TicketFilter.upcoming => _tr(
        l10n,
        en: 'Upcoming',
        am: 'መጪ',
        om: 'Dhufaa',
        ti: 'ዝመጽእ',
      ),
      TicketFilter.used => _tr(
        l10n,
        en: 'Used',
        am: 'የተጠቀሙባቸው',
        om: 'Kan fayyadamame',
        ti: 'ዝተጠቕሙሉ',
      ),
      TicketFilter.cancelled => _tr(
        l10n,
        en: 'Cancelled',
        am: 'የተሰረዙ',
        om: 'Kan haqame',
        ti: 'ዝተሰረዙ',
      ),
      TicketFilter.expired => _tr(
        l10n,
        en: 'Expired',
        am: 'ጊዜው ያለፈበት',
        om: 'Kan yeroon itti darbe',
        ti: 'ግዜኡ ዝሓለፈ',
      ),
    };
  }
}

enum TicketFilter { all, upcoming, used, cancelled, expired }

class SmartTripTicket {
  const SmartTripTicket({
    required this.id,
    required this.ticketNumber,
    required this.bookingReference,
    this.bookingId,
    this.bookingSeatId,
    required this.origin,
    required this.destination,
    required this.departureAt,
    required this.status,
    this.arrivalAt,
    this.issuedAt,
    this.passengerName,
    this.seatNumber,
    this.operatorName,
    this.fareAmount,
    this.currency = 'ETB',
  });

  final String id;
  final String ticketNumber;
  final String bookingReference;
  final String? bookingId;
  final String? bookingSeatId;
  final String origin;
  final String destination;
  final DateTime departureAt;
  final String status;
  final DateTime? arrivalAt;
  final DateTime? issuedAt;
  final String? passengerName;
  final String? seatNumber;
  final String? operatorName;
  final double? fareAmount;
  final String currency;

  String get _normalized => status.trim().toLowerCase();

  bool get isCancelled =>
      _normalized.contains('cancel') || _normalized.contains('refund');

  bool get isUsed =>
      _normalized.contains('used') ||
      _normalized.contains('boarded') ||
      _normalized.contains('completed');

  bool get isExpired => !isCancelled && !isUsed && _normalized.contains('expire');

  bool get isUpcoming => !isCancelled && !isUsed && !isExpired;

  bool get canShowQr => isUpcoming || isUsed;

  bool get canStartTrip => isUpcoming;

  factory SmartTripTicket.fromJson(Map<String, dynamic> json) {
    String? strOrNull(Object? v) {
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    DateTime? parseDt(Object? v) {
      final s = strOrNull(v);
      return s == null ? null : DateTime.tryParse(s);
    }

    final trip = json['trip'] is Map<String, dynamic>
        ? json['trip'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final booking = json['booking'] is Map<String, dynamic>
        ? json['booking'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return SmartTripTicket(
      id: strOrNull(json['id']) ?? '',
      ticketNumber:
          strOrNull(json['ticket_number'] ?? json['ticketNumber']) ?? '',
      bookingId: strOrNull(json['booking_id'] ?? json['bookingId']),
      bookingSeatId: strOrNull(
        json['booking_seat_id'] ?? json['bookingSeatId'],
      ),
      bookingReference:
          strOrNull(
            json['booking_reference'] ??
                booking['booking_reference'] ??
                json['booking_id'],
          ) ??
          '',
      origin:
          strOrNull(json['origin'] ?? trip['origin'] ?? trip['from_city']) ??
          'Origin',
      destination:
          strOrNull(
            json['destination'] ?? trip['destination'] ?? trip['to_city'],
          ) ??
          'Destination',
      departureAt:
          parseDt(
            json['departure_time'] ??
                json['departure_at'] ??
                trip['departure_time'],
          ) ??
          DateTime.now(),
      status: strOrNull(json['status'] ?? json['ticket_status']) ?? 'valid',
      arrivalAt: parseDt(json['arrival_time'] ?? json['arrival_at']),
      issuedAt: parseDt(json['issued_at'] ?? json['created_at']),
      passengerName: strOrNull(
        json['passenger_name'] ?? booking['passenger_name'],
      ),
      seatNumber: strOrNull(json['seat_number'] ?? json['seat_label']),
      operatorName: strOrNull(json['operator_name'] ?? trip['operator_name']),
      fareAmount: (json['fare_amount'] is num)
          ? (json['fare_amount'] as num).toDouble()
          : double.tryParse(
              strOrNull(json['fare_amount'] ?? json['amount']) ?? '',
            ),
      currency: strOrNull(json['currency']) ?? 'ETB',
    );
  }

  SmartTripTicket copyWith({
    String? id,
    String? ticketNumber,
    String? bookingReference,
    String? origin,
    String? destination,
    DateTime? departureAt,
    String? status,
    DateTime? arrivalAt,
    DateTime? issuedAt,
    String? passengerName,
    String? seatNumber,
    String? operatorName,
    double? fareAmount,
    String? currency,
  }) {
    return SmartTripTicket(
      id: id ?? this.id,
      ticketNumber: ticketNumber ?? this.ticketNumber,
      bookingReference: bookingReference ?? this.bookingReference,
      origin: origin ?? this.origin,
      destination: destination ?? this.destination,
      departureAt: departureAt ?? this.departureAt,
      status: status ?? this.status,
      arrivalAt: arrivalAt ?? this.arrivalAt,
      issuedAt: issuedAt ?? this.issuedAt,
      passengerName: passengerName ?? this.passengerName,
      seatNumber: seatNumber ?? this.seatNumber,
      operatorName: operatorName ?? this.operatorName,
      fareAmount: fareAmount ?? this.fareAmount,
      currency: currency ?? this.currency,
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _TicketsScreenState._border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$count',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _TicketsScreenState._textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? _TicketsScreenState._primary : Colors.white,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? _TicketsScreenState._primary
                  : _TicketsScreenState._border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? Colors.white
                      : _TicketsScreenState._textPrimary,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.22)
                      : const Color(0xFFF2F4F7),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: selected
                        ? Colors.white
                        : _TicketsScreenState._textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({
    required this.ticket,
    required this.l10n,
    required this.onTap,
    required this.onCopy,
  });

  final SmartTripTicket ticket;
  final AppLocalizations? l10n;
  final VoidCallback onTap;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _TicketsScreenState._border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            ticket.ticketNumber,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: _TicketsScreenState._primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: onCopy,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Text(
                              _TicketsScreenState._tr(
                                l10n,
                                en: 'Copy',
                                am: 'ቅዳ',
                                om: 'Garagalchi',
                                ti: 'ቅዳሕ',
                              ),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _TicketsScreenState._textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusBadge(status: ticket.status, l10n: l10n),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      ticket.origin,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: _TicketsScreenState._textPrimary,
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: _TicketsScreenState._textSecondary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      ticket.destination,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: _TicketsScreenState._textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: _TicketsScreenState._border),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.schedule_rounded,
                    size: 15,
                    color: _TicketsScreenState._textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _formatDateTime(ticket.departureAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _TicketsScreenState._textSecondary,
                      ),
                    ),
                  ),
                  if (_hasText(ticket.seatNumber)) ...<Widget>[
                    const SizedBox(width: 10),
                    Text(
                      '${_TicketsScreenState._tr(l10n, en: 'Seat', am: 'መቀመጫ', om: 'Teessoo', ti: 'መናበሪ')} ${ticket.seatNumber!}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _TicketsScreenState._textPrimary,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JourneyPanel extends StatelessWidget {
  const _JourneyPanel({required this.ticket, required this.l10n});

  final SmartTripTicket ticket;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _TicketsScreenState._background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _TicketsScreenState._border),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _TicketsScreenState._tr(
                    l10n,
                    en: 'ORIGIN',
                    am: 'መነሻ',
                    om: "KA'UMSA",
                    ti: 'መበገሲ',
                  ),
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: _TicketsScreenState._textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  ticket.origin,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _TicketsScreenState._textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Icon(
              Icons.directions_bus_rounded,
              color: _TicketsScreenState._primary,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  _TicketsScreenState._tr(
                    l10n,
                    en: 'DESTINATION',
                    am: 'መድረሻ',
                    om: 'GAHUMSA',
                    ti: 'መበጽሒ',
                  ),
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: _TicketsScreenState._textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  ticket.destination,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _TicketsScreenState._textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status, required this.l10n});

  final String status;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    final String normalized = status.trim().toLowerCase();

    Color bg = const Color(0xFFEFF4FF);
    Color fg = const Color(0xFF155EEF);
    String label = status.trim().isEmpty
        ? _TicketsScreenState._tr(
            l10n,
            en: 'Upcoming',
            am: 'መጪ',
            om: 'Dhufaa',
            ti: 'ዝመጽእ',
          )
        : status.trim();

    if (normalized.contains('cancel') || normalized.contains('refund')) {
      bg = const Color(0xFFFEF3F2);
      fg = const Color(0xFFB42318);
      label = _TicketsScreenState._tr(
        l10n,
        en: 'Cancelled',
        am: 'የተሰረዘ',
        om: 'Haqameera',
        ti: 'ተሰሪዙ',
      );
    } else if (normalized.contains('used') ||
        normalized.contains('boarded') ||
        normalized.contains('completed')) {
      bg = const Color(0xFFECFDF3);
      fg = const Color(0xFF067647);
      label = _TicketsScreenState._tr(
        l10n,
        en: 'Used',
        am: 'የተጠቀሙበት',
        om: 'Fayyadamameera',
        ti: 'ተጠቒምሉ',
      );
    } else if (normalized.contains('expire')) {
      bg = const Color(0xFFFFFAEB);
      fg = const Color(0xFFB54708);
      label = _TicketsScreenState._tr(
        l10n,
        en: 'Expired',
        am: 'ጊዜው ያለፈበት',
        om: 'Yeroon darbeera',
        ti: 'ግዜኡ ሓሊፉ',
      );
    } else if (normalized.contains('confirm') ||
        normalized.contains('paid') ||
        normalized.contains('active') ||
        normalized.contains('upcoming')) {
      bg = const Color(0xFFEFF4FF);
      fg = const Color(0xFF155EEF);
      label = _TicketsScreenState._tr(
        l10n,
        en: 'Upcoming',
        am: 'መጪ',
        om: 'Dhufaa',
        ti: 'ዝመጽእ',
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, this.trailing});

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: _TicketsScreenState._textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: _TicketsScreenState._textPrimary,
              ),
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 4),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _NoticeBox extends StatelessWidget {
  const _NoticeBox({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _TicketsScreenState._border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 19, color: _TicketsScreenState._textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                height: 1.45,
                color: _TicketsScreenState._textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState({required this.l10n});

  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const CircularProgressIndicator(color: _TicketsScreenState._primary),
          const SizedBox(height: 14),
          Text(
            _TicketsScreenState._tr(
              l10n,
              en: 'Loading your tickets...',
              am: 'ትኬቶችዎን በመጫን ላይ...',
              om: "Tikeetota keessan fe'aa jira...",
              ti: 'ትኬታትኩም ኣብ ምጽዓን...',
            ),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _TicketsScreenState._textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _NotConnectedState extends StatelessWidget {
  const _NotConnectedState({required this.onRefresh, required this.l10n});

  final VoidCallback onRefresh;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _TicketsScreenState._border),
      ),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.link_off_rounded,
            size: 40,
            color: _TicketsScreenState._textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            _TicketsScreenState._tr(
              l10n,
              en: 'Ticket service not connected',
              am: 'የትኬት አገልግሎት አልተገናኘም',
              om: "Tajaajilli tikeetii hin walqabsiifamne",
              ti: 'ኣገልግሎት ትኬት ኣይተኣሳሰረን',
            ),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _TicketsScreenState._textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _TicketsScreenState._tr(
              l10n,
              en: 'Connect a ticket loader to view tickets from your account.',
              am: 'ከመለያዎ ትኬቶችን ለማየት የትኬት መጫኛ (ticket loader) ያገናኙ።',
              om: "Tikeetota herrega keessanii arguuf fe'aa tikeetii walqabsiisaa.",
              ti: 'ካብ ሕሳብኩም ትኬታት ንምርኣይ መጽዓኒ ትኬት (ticket loader) ኣራኽቡ።',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: _TicketsScreenState._textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(
              _TicketsScreenState._tr(
                l10n,
                en: 'Check again',
                am: 'እንደገና ያረጋግጡ',
                om: 'Irra deebi\'ii ilaalaa',
                ti: 'ደጊምኩም ኣረጋግጹ',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.hasTickets,
    required this.onClear,
    required this.onRefresh,
    required this.l10n,
  });

  final bool hasTickets;
  final VoidCallback onClear;
  final VoidCallback onRefresh;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _TicketsScreenState._border),
      ),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.confirmation_number_outlined,
            size: 40,
            color: _TicketsScreenState._textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            hasTickets
                ? _TicketsScreenState._tr(
                    l10n,
                    en: 'No matching tickets',
                    am: 'የሚዛመድ ትኬት አልተገኘም',
                    om: 'Tikeetiin walsimu hin argamne',
                    ti: 'ዝሰማማዕ ትኬት ኣይተረኽበን',
                  )
                : _TicketsScreenState._tr(
                    l10n,
                    en: 'No tickets yet',
                    am: 'እስካሁን ትኬት የለም',
                    om: 'Hanga ammaa tikeetiin hin jiru',
                    ti: 'ክሳብ ሕጂ ትኬት የለን',
                  ),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _TicketsScreenState._textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasTickets
                ? _TicketsScreenState._tr(
                    l10n,
                    en: 'Try adjusting your search or filter.',
                    am: 'ፍለጋዎን ወይም ማጣሪያዎን ለውጠው ይሞክሩ።',
                    om: 'Barbaacha ykn calaltuu keessan sirreessaa yaalaa.',
                    ti: 'ምድላይኩም ወይ መጽረዪኹም ቀዪርኩም ፈትኑ።',
                  )
                : _TicketsScreenState._tr(
                    l10n,
                    en: 'Booked tickets will appear here once issued.',
                    am: 'የተያዙ ትኬቶች እንደተሰጡ እዚህ ይታያሉ።',
                    om: "Tikeetonni qabaman erga kennamanii asitti mul'atu.",
                    ti: 'ዝተሓዙ ትኬታት ምስ ተዋህቡ ኣብዚ ይርኣዩ።',
                  ),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: _TicketsScreenState._textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          hasTickets
              ? OutlinedButton(
                  onPressed: onClear,
                  child: Text(
                    _TicketsScreenState._tr(
                      l10n,
                      en: 'Reset filters',
                      am: 'ማጣሪያ ዳግም ያስጀምሩ',
                      om: 'Calaltuu deebisaa',
                      ti: 'መጽረዪ ዳግም ጀምሩ',
                    ),
                  ),
                )
              : OutlinedButton.icon(
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(
                    _TicketsScreenState._tr(
                      l10n,
                      en: 'Refresh',
                      am: 'ያድሱ',
                      om: 'Haaromsaa',
                      ti: 'ኣሐድስ',
                    ),
                  ),
                ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.message,
    required this.onRetry,
    required this.l10n,
  });

  final String message;
  final VoidCallback onRetry;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _TicketsScreenState._border),
      ),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.error_outline_rounded,
            size: 40,
            color: Color(0xFFB42318),
          ),
          const SizedBox(height: 12),
          Text(
            _TicketsScreenState._tr(
              l10n,
              en: 'Unable to load tickets',
              am: 'ትኬቶችን መጫን አልተቻለም',
              om: "Tikeetota fe'uun hin danda'amne",
              ti: 'ትኬታት ምጽዓን ኣይተኻእለን',
            ),
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _TicketsScreenState._textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: _TicketsScreenState._textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: _TicketsScreenState._primary,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(
              _TicketsScreenState._tr(
                l10n,
                en: 'Try again',
                am: 'እንደገና ይሞክሩ',
                om: 'Irra deebi\'ii yaalaa',
                ti: 'ደጊምኩም ፈትኑ',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

bool _hasText(String? value) => value != null && value.trim().isNotEmpty;

String _formatDateTime(DateTime dt) {
  final DateTime local = dt.toLocal();
  const List<String> months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final String month = months[local.month - 1];
  final String day = local.day.toString().padLeft(2, '0');
  final int hour24 = local.hour;
  final String period = hour24 >= 12 ? 'PM' : 'AM';
  final int hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final String minute = local.minute.toString().padLeft(2, '0');
  return '$month $day, ${local.year} · $hour12:$minute $period';
}

String _formatFare(double amount, String currency) {
  final String fixed = amount.toStringAsFixed(2);
  final List<String> parts = fixed.split('.');
  final String whole = parts[0];
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < whole.length; i++) {
    buffer.write(whole[i]);
    final int remaining = whole.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) {
      buffer.write(',');
    }
  }
  final String code = currency.trim().isEmpty ? 'ETB' : currency.trim();
  return '${buffer.toString()}.${parts[1]} $code';
}
