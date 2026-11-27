import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_router.dart';
import '../core/app_services.dart';
import '../l10n/app_localizations.dart';
import '../main.dart' show AppLanguageController;

/// SmartTrip Ethiopia — passenger booking screen.
///
/// Security & Architecture:
/// The backend independently validates trip details, seat availability,
/// fares, discounts, service fees, authentication, and booking ownership.
/// Client-side fare calculations provide immediate UI feedback prior to
/// server confirmation.

typedef BookingSubmitCallback =
    Future<BookingSubmissionResult> Function(BookingSubmissionRequest request);

typedef PaymentProceedCallback = void Function(PaymentProceedRequest request);

@immutable
class BookingSubmissionRequest {
  const BookingSubmissionRequest({
    required this.tripId,
    required this.seatIds,
    required this.passengerName,
    required this.passengerPhone,
    required this.passengerEmail,
    required this.serviceFee,
    required this.discountAmount,
  });

  final String tripId;
  final List<String> seatIds;
  final String passengerName;
  final String passengerPhone;
  final String? passengerEmail;
  final double serviceFee;
  final double discountAmount;
}

@immutable
class BookingSubmissionResult {
  const BookingSubmissionResult({
    required this.bookingId,
    required this.status,
    this.reference,
    this.message,
  });

  final String bookingId;
  final String status;
  final String? reference;
  final String? message;

  bool get isPendingPayment {
    final String normalized = status.trim().toUpperCase().replaceAll('-', '_');
    return normalized.contains('PENDING') || normalized.contains('UNPAID');
  }
}

@immutable
class PaymentProceedRequest {
  const PaymentProceedRequest({
    required this.bookingId,
    required this.bookingReference,
    required this.status,
    required this.amount,
    required this.currency,
    required this.passengerName,
    required this.passengerPhone,
    this.passengerEmail,
    required this.tripId,
    required this.tripTitle,
    required this.seatIds,
    required this.seatLabels,
  });

  final String bookingId;
  final String bookingReference;
  final String status;
  final double amount;
  final String currency;
  final String passengerName;
  final String passengerPhone;
  final String? passengerEmail;
  final String tripId;
  final String tripTitle;
  final List<String> seatIds;
  final List<String> seatLabels;
}

class BookingScreen extends StatefulWidget {
  const BookingScreen({
    super.key,
    required this.tripId,
    required this.tripTitle,
    required this.origin,
    required this.destination,
    required this.departureAt,
    required this.selectedSeatIds,
    required this.farePerSeat,
    required this.onSubmitBooking,
    this.onProceedToPayment,
    this.paymentRouteName = AppRoutes.payment,
    this.homeRouteName = AppRoutes.home,
    this.selectedSeatLabels = const <String>[],
    this.selectedSeatFares = const <double>[],
    this.currency = 'ETB',
    this.serviceFee = 0,
    this.discountAmount = 0,
    this.maxSelectableSeats = 6,
  });

  final String tripId;
  final String tripTitle;
  final String origin;
  final String destination;
  final DateTime departureAt;

  /// Actual backend seat identifiers.
  final List<String> selectedSeatIds;

  /// Human-readable seat labels.
  final List<String> selectedSeatLabels;

  /// Display fare for each selected seat, in matching ID order.
  final List<double> selectedSeatFares;

  /// Base fare estimate. Backend remains authoritative.
  final double farePerSeat;

  final double serviceFee;
  final double discountAmount;
  final String currency;
  final int maxSelectableSeats;
  final String paymentRouteName;
  final String homeRouteName;

  final BookingSubmitCallback onSubmitBooking;
  final PaymentProceedCallback? onProceedToPayment;

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  static const double _vipSurcharge = 50.0;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static final RegExp _digitPattern = RegExp(r'[0-9\u1369-\u137C]');
  static final RegExp _nameAllowedPattern = RegExp(
    r"^[A-Za-z\u1200-\u137F\s\-']+$",
  );

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _passengerNameController =
      TextEditingController();
  final TextEditingController _passengerPhoneController =
      TextEditingController();
  final TextEditingController _passengerEmailController =
      TextEditingController();

  bool _isSubmitting = false;
  bool _hasSubmitted = false;
  String? _errorMessage;
  BookingSubmissionResult? _bookingResult;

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
    } catch (_) {}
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
      icon: const Icon(Icons.translate_rounded),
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

  int get _seatCount => widget.selectedSeatIds.length;

  bool _isValidUuid(String value) => _uuidPattern.hasMatch(value.trim());

  bool _isVipSeatLabel(String label) {
    final RegExpMatch? match = RegExp(r'^\s*(\d+)').firstMatch(label.trim());
    return match != null && match.group(1) == '1';
  }

  List<double> get _resolvedSeatFares {
    if (widget.selectedSeatFares.length == _seatCount && _seatCount > 0) {
      return List<double>.unmodifiable(widget.selectedSeatFares);
    }

    final bool hasLabels = widget.selectedSeatLabels.length == _seatCount;
    return List<double>.unmodifiable(
      List<double>.generate(_seatCount, (int index) {
        final bool isVip =
            hasLabels && _isVipSeatLabel(widget.selectedSeatLabels[index]);
        return widget.farePerSeat + (isVip ? _vipSurcharge : 0.0);
      }),
    );
  }

  double get _subtotal {
    return _resolvedSeatFares.fold<double>(
      0.0,
      (double total, double fare) => total + fare,
    );
  }

  double get _estimatedTotal {
    final double total = _subtotal + widget.serviceFee - widget.discountAmount;
    return total < 0 ? 0.0 : total;
  }

  bool get _hasValidBookingInput {
    final List<String> ids = widget.selectedSeatIds
        .map((String id) => id.trim())
        .toList(growable: false);

    final bool validFares =
        widget.selectedSeatFares.isEmpty ||
        (widget.selectedSeatFares.length == _seatCount &&
            widget.selectedSeatFares.every(
              (double fare) => fare.isFinite && fare >= 0,
            ));

    return widget.tripId.trim().isNotEmpty &&
        _seatCount > 0 &&
        _seatCount <= widget.maxSelectableSeats &&
        widget.maxSelectableSeats > 0 &&
        ids.every((String id) => id.isNotEmpty) &&
        ids.toSet().length == _seatCount &&
        widget.farePerSeat.isFinite &&
        widget.farePerSeat >= 0 &&
        widget.serviceFee.isFinite &&
        widget.serviceFee >= 0 &&
        widget.discountAmount.isFinite &&
        widget.discountAmount >= 0 &&
        widget.discountAmount <= _subtotal + widget.serviceFee &&
        _subtotal.isFinite &&
        validFares;
  }

  @override
  void dispose() {
    _passengerNameController.dispose();
    _passengerPhoneController.dispose();
    _passengerEmailController.dispose();
    super.dispose();
  }

  String _formatDateTime(DateTime value) {
    final DateTime local = value.toLocal();
    final String date =
        '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/'
        '${local.year}';

    final int hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final String minute = local.minute.toString().padLeft(2, '0');
    final String period = local.hour >= 12 ? 'PM' : 'AM';

    return '$date · $hour:$minute $period';
  }

  String _formatMoney(double value) {
    final List<String> parts = value.toStringAsFixed(2).split('.');
    final String whole = parts[0];
    final StringBuffer buffer = StringBuffer();

    for (int i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(whole[i]);
    }

    return '$buffer.${parts[1]} ${widget.currency}';
  }

  String _farePerSeatLabel(AppLocalizations? l10n) {
    final List<double> fares = _resolvedSeatFares;
    if (fares.isEmpty) {
      return _formatMoney(widget.farePerSeat);
    }

    final bool allEqual = fares.every((double fare) => fare == fares.first);
    if (allEqual) {
      return _formatMoney(fares.first);
    }

    return _tr(
      l10n,
      en: 'Varies by selected seat',
      am: 'እንደተመረጠው መቀመጫ ይለያያል',
      om: "Teessoo filatameen adda ta'a",
      ti: 'ብዝተመርጸ መናበሪ ይፈላለ',
    );
  }

  String? _validateName(String? value, AppLocalizations? l10n) {
    final String name = value?.trim() ?? '';

    if (name.isEmpty) {
      return _tr(
        l10n,
        en: 'Enter the passenger full name.',
        am: 'የተሳፋሪውን ሙሉ ስም ያስገቡ።',
        om: 'Maqaa guutuu imaltootaa galchaa.',
        ti: 'ምሉእ ስም ተጓዓዚ ኣእትዉ።',
      );
    }

    if (_digitPattern.hasMatch(name)) {
      return _tr(
        l10n,
        en: 'Numbers are not allowed in the passenger name.',
        am: 'በተሳፋሪ ስም ውስጥ ቁጥር ማስገባት አይፈቀድም።',
        om: 'Maqaa imaltootaa keessatti lakkoofsi hin eeyyamamu.',
        ti: 'ኣብ ስም ተጓዓዚ ቁጽሪ ምእታው ኣይፍቀድን።',
      );
    }

    if (name.length < 2) {
      return _tr(
        l10n,
        en: 'The name must contain at least 2 characters.',
        am: 'ስሙ ቢያንስ 2 ፊደላት ሊኖሩት ይገባል።',
        om: 'Maqaan yoo xiqqaate qubee 2 qabaachuu qaba.',
        ti: 'እቲ ስም እንተወሓደ 2 ፊደላት ክህልዎ ኣለዎ።',
      );
    }

    if (name.length > 120) {
      return _tr(
        l10n,
        en: 'The name cannot exceed 120 characters.',
        am: 'ስሙ ከ120 ፊደላት መብለጥ የለበትም።',
        om: 'Maqaan qubee 120 caaluu hin qabu.',
        ti: 'እቲ ስም ካብ 120 ፊደላት ክበልጽ የብሉን።',
      );
    }

    if (name.contains(RegExp(r'[\x00-\x1F\x7F]')) ||
        !_nameAllowedPattern.hasMatch(name)) {
      return _tr(
        l10n,
        en: 'The name must contain letters only.',
        am: 'ስሙ ትክክለኛ የፊደል ስም ብቻ መሆን አለበት።',
        om: 'Maqaan qubee qofa qabaachuu qaba.',
        ti: 'እቲ ስም ፊደላት ጥራይ ክሕዝ ኣለዎ።',
      );
    }

    return null;
  }

  String? _validatePhone(String? value, AppLocalizations? l10n) {
    final String phone = value?.trim() ?? '';

    if (phone.isEmpty) {
      return _tr(
        l10n,
        en: 'Enter the passenger phone number.',
        am: 'የተሳፋሪውን ስልክ ቁጥር ያስገቡ።',
        om: 'Lakkoofsa bilbilaa imaltootaa galchaa.',
        ti: 'ቁጽሪ ስልኪ ተጓዓዚ ኣእትዉ።',
      );
    }

    final String normalized = phone.replaceAll(RegExp(r'[\s()-]'), '');

    final bool valid = RegExp(
      r'^(?:(?:\+?251)?(?:9|7)\d{8}|0[97]\d{8})$',
    ).hasMatch(normalized);

    if (!valid) {
      return _tr(
        l10n,
        en: 'Enter a valid Ethiopian mobile number.',
        am: 'ትክክለኛ የኢትዮጵያ ሞባይል ቁጥር ያስገቡ።',
        om: 'Lakkoofsa mobaayilaa Itoophiyaa sirrii galchaa.',
        ti: 'ቅኑዕ ቁጽሪ ሞባይል ኢትዮጵያ ኣእትዉ።',
      );
    }

    return null;
  }

  String? _validateEmail(String? value, AppLocalizations? l10n) {
    final String email = value?.trim() ?? '';

    if (email.isEmpty) return null;

    if (email.length > 254 ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return _tr(
        l10n,
        en: 'Enter a valid email address.',
        am: 'ትክክለኛ የኢሜይል አድራሻ ያስገቡ።',
        om: 'Teessoo iimeelii sirrii galchaa.',
        ti: 'ቅኑዕ ኣድራሻ ኢመይል ኣእትዉ።',
      );
    }

    return null;
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _extractErrorMessage(Object error, AppLocalizations? l10n) {
    try {
      final dynamic dynamicError = error;
      final dynamic message = dynamicError.message;
      if (message is String && message.trim().isNotEmpty) {
        return message.trim();
      }
    } catch (_) {}

    final String text = error.toString().trim();
    if (text.isNotEmpty) {
      return text;
    }

    return _tr(
      l10n,
      en: 'We could not complete your booking request. Check your connection and your bookings before retrying.',
      am: 'የቦታ ማስያዝ ጥያቄዎን ማጠናቀቅ አልቻልንም። እንደገና ከመሞከርዎ በፊት ግንኙነትዎን እና ትዕዛዞችዎን ያረጋግጡ።',
      om: "Gaaffii qabiinsaa keessanii xumuruu hin dandeenye. Irra deebitanii yaaluun dura walqunnamtiifi qabiinsa keessan mirkaneessaa.",
      ti: 'ሕቶ ምሓዝ ቦታኹም ክንዛዝም ኣይከኣልናን። ደጊምኩም ቅድሚ ምፍታንኩም ርክብኩምን ትእዛዛትኩምን ኣረጋግጹ።',
    );
  }

  Future<void> _submitBooking() async {
    FocusScope.of(context).unfocus();

    if (_isSubmitting || _hasSubmitted) return;

    final AppLocalizations? l10n = AppLocalizations.of(context);

    if (!_hasValidBookingInput) {
      setState(() {
        _errorMessage = _tr(
          l10n,
          en: 'The selected trip or seats are invalid. Return to seat selection and try again.',
          am: 'የተመረጠው ጉዞ ወይም መቀመጫዎች ትክክል አይደሉም። ወደ መቀመጫ መምረጫ ተመልሰው እንደገና ይሞክሩ።',
          om: "Imalli ykn teessoon filatame sirrii miti. Gara filannoo teessootti deebi'aa irra deebi'ii yaalaa.",
          ti: 'ዝተመርጸ ጉዕዞ ወይ መናበሪታት ቅኑዕ ኣይኮነን። ናብ ምርጫ መናበሪ ተመሊስኩም ደጊምኩም ፈትኑ።',
        );
      });
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final String emailText = _passengerEmailController.text.trim();
      final BookingSubmissionRequest request = BookingSubmissionRequest(
        tripId: widget.tripId,
        seatIds: List<String>.unmodifiable(
          widget.selectedSeatIds.map((String id) => id.trim()),
        ),
        passengerName: _passengerNameController.text.trim(),
        passengerPhone: _passengerPhoneController.text.trim(),
        passengerEmail: emailText.isEmpty ? null : emailText,
        serviceFee: widget.serviceFee,
        discountAmount: widget.discountAmount,
      );

      final BookingSubmissionResult result = await widget.onSubmitBooking(
        request,
      );

      if (!mounted) return;

      setState(() {
        _bookingResult = result;
        _hasSubmitted = true;
        _isSubmitting = false;
      });
    } catch (error) {
      if (!mounted) return;

      final AppLocalizations? currentL10n = AppLocalizations.of(context);
      setState(() {
        _isSubmitting = false;
        _errorMessage = _extractErrorMessage(error, currentL10n);
      });
    }
  }

  void _handleProceedToPayment(BookingSubmissionResult result) {
    if (!mounted) return;

    final AppLocalizations? l10n = AppLocalizations.of(context);
    final String cleanBookingId = result.bookingId.trim();
    if (cleanBookingId.isEmpty || !_isValidUuid(cleanBookingId)) {
      _showSnack(
        _tr(
          l10n,
          en: 'Invalid booking UUID ("$cleanBookingId"). Please submit a valid booking first.',
          am: 'የማይሰራ የቦታ ማስያዝ UUID ("$cleanBookingId")። እባክዎ መጀመሪያ ትክክለኛ ቦታ ያስይዙ።',
          om: 'UUID qabiinsaa sirrii hin taane ("$cleanBookingId"). Maaloo dura qabiinsa sirrii galchaa.',
          ti: 'ዘይሰርሕ UUID ምሓዝ ቦታ ("$cleanBookingId")። በጃኹም ቅድም ቅኑዕ ቦታ ሕዙ።',
        ),
      );
      return;
    }

    final String trimmedRef = result.reference?.trim() ?? '';
    final String emailText = _passengerEmailController.text.trim();
    final List<String> labels = widget.selectedSeatLabels.length == _seatCount
        ? List<String>.unmodifiable(widget.selectedSeatLabels)
        : List<String>.unmodifiable(
            List<String>.generate(
              _seatCount,
              (int index) => 'Seat ${index + 1}',
            ),
          );

    final double cleanAmount = _estimatedTotal > 0
        ? _estimatedTotal
        : (widget.farePerSeat > 0 ? widget.farePerSeat * _seatCount : 120.0);

    final String cleanOrigin = widget.origin.trim().isNotEmpty
        ? widget.origin.trim()
        : (widget.tripTitle.trim().isNotEmpty
              ? widget.tripTitle.trim()
              : 'Origin');

    final String cleanDestination = widget.destination.trim().isNotEmpty
        ? widget.destination.trim()
        : 'Destination';

    final PaymentProceedRequest proceedRequest = PaymentProceedRequest(
      bookingId: cleanBookingId,
      bookingReference: trimmedRef.isEmpty ? cleanBookingId : trimmedRef,
      status: result.status,
      amount: cleanAmount,
      currency: widget.currency.trim().isEmpty ? 'ETB' : widget.currency.trim(),
      passengerName: _passengerNameController.text.trim(),
      passengerPhone: _passengerPhoneController.text.trim(),
      passengerEmail: emailText.isEmpty ? null : emailText,
      tripId: widget.tripId,
      tripTitle: widget.tripTitle,
      seatIds: List<String>.unmodifiable(
        widget.selectedSeatIds.map((String id) => id.trim()),
      ),
      seatLabels: labels,
    );

    if (widget.onProceedToPayment != null) {
      widget.onProceedToPayment!(proceedRequest);
      return;
    }

    final String targetPaymentRoute = widget.paymentRouteName.trim().isEmpty
        ? AppRoutes.payment
        : widget.paymentRouteName.trim();
    final String fallbackHomeRoute = widget.homeRouteName.trim().isEmpty
        ? AppRoutes.home
        : widget.homeRouteName.trim();

    try {
      Navigator.of(context).pushNamed(
        targetPaymentRoute,
        arguments: PaymentArguments(
          bookingId: proceedRequest.bookingId,
          amount: proceedRequest.amount,
          currency: proceedRequest.currency,
          origin: cleanOrigin,
          destination: cleanDestination,
          departureDate: widget.departureAt,
          seatNumbers: proceedRequest.seatLabels,
        ),
      );
    } catch (_) {
      Navigator.of(context).pushNamedAndRemoveUntil(
        fallbackHomeRoute,
        (Route<dynamic> route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _tr(
            l10n,
            en: 'Passenger Booking',
            am: 'የተሳፋሪ ቦታ ማስያዝ',
            om: 'Qabiinsa Imaltootaa',
            ti: 'ምሓዝ ቦታ ተጓዓዚ',
          ),
        ),
        centerTitle: false,
        actions: <Widget>[_buildAppBarLanguageAction(l10n)],
      ),
      body: SafeArea(
        child: _bookingResult != null
            ? _buildSuccessView(theme, l10n)
            : !_hasValidBookingInput
            ? _buildInvalidBookingView(theme, l10n)
            : Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: <Widget>[
                    _buildProgressHeader(theme, l10n),
                    const SizedBox(height: 20),
                    _buildTripCard(theme, l10n),
                    const SizedBox(height: 20),
                    _buildSectionHeading(
                      theme,
                      icon: Icons.person_outline,
                      title: _tr(
                        l10n,
                        en: 'Passenger information',
                        am: 'የተሳፋሪ መረጃ',
                        om: 'Odeeffannoo imaltootaa',
                        ti: 'ሓበሬታ ተጓዓዚ',
                      ),
                      subtitle: _tr(
                        l10n,
                        en: 'Enter the details of the person travelling.',
                        am: 'የሚጓዘውን ሰው ዝርዝር መረጃ ያስገቡ።',
                        om: 'Odeeffannoo nama imaluu galchaa.',
                        ti: 'ዝርዝር ሓበሬታ ናይቲ ዝጉዕዝ ሰብ ኣእትዉ።',
                      ),
                    ),
                    const SizedBox(height: 14),
                    _buildPassengerFields(l10n),
                    const SizedBox(height: 22),
                    _buildSectionHeading(
                      theme,
                      icon: Icons.receipt_long_outlined,
                      title: _tr(
                        l10n,
                        en: 'Fare summary',
                        am: 'የክፍያ ማጠቃለያ',
                        om: 'Cuunfaa kaffaltii',
                        ti: 'ጽማቕ ክፍሊት',
                      ),
                      subtitle: _tr(
                        l10n,
                        en: 'Review the estimated amount before continuing.',
                        am: 'ከመቀጠልዎ በፊት የተገመተውን ክፍያ ይከልሱ።',
                        om: 'Itti fufuu keessanii dura tilmaama kaffaltii ilaalaa.',
                        ti: 'ቅድሚ ምቕጻልኩም ግምታዊ ክፍሊት ርኣዩ።',
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildFareCard(theme, l10n),
                    const SizedBox(height: 16),
                    _buildImportantNotice(theme, l10n),
                    if (_errorMessage != null) ...<Widget>[
                      const SizedBox(height: 16),
                      _buildErrorBanner(theme, l10n),
                    ],
                    const SizedBox(height: 24),
                    Semantics(
                      button: true,
                      enabled: !_isSubmitting,
                      label: _tr(
                        l10n,
                        en: 'Reserve $_seatCount selected seats',
                        am: '$_seatCount የተመረጡ መቀመጫዎችን ያስይዙ',
                        om: 'Teessoo filatame $_seatCount qabadhaa',
                        ti: '$_seatCount ዝተመርጹ መናበሪታት ሕዙ',
                      ),
                      child: SizedBox(
                        height: 54,
                        child: FilledButton.icon(
                          onPressed: _isSubmitting ? null : _submitBooking,
                          icon: _isSubmitting
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.event_seat_outlined),
                          label: Text(
                            _isSubmitting
                                ? _tr(
                                    l10n,
                                    en: 'Submitting booking...',
                                    am: 'ቦታ በማስያዝ ላይ...',
                                    om: 'Qabiinsa ergaa jira...',
                                    ti: 'ቦታ ኣብ ምሓዝ...',
                                  )
                                : _tr(
                                    l10n,
                                    en: 'Reserve seats',
                                    am: 'መቀመጫዎችን ያስይዙ',
                                    om: 'Teessoo qabadhaa',
                                    ti: 'መናበሪታት ሕዙ',
                                  ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _tr(
                        l10n,
                        en: 'Your booking request does not mean payment has been completed. Follow the payment step after a successful reservation.',
                        am: 'የቦታ ማስያዝ ጥያቄዎ ክፍያ መጠናቀቁን አያመለክትም። ቦታ ማስያዝ ከተሳካ በኋላ የክፍያውን ደረጃ ይከተሉ።',
                        om: "Gaaffiin qabiinsaa keessanii kaffaltiin xumuramuu hin agarsiisu. Qabiinsi erga milkaa'ee booda tarkaanfii kaffaltii hordofaa.",
                        ti: 'ሕቶ ምሓዝ ቦታኹም ክፍሊት ምዝዛሙ ኣየመልክትን። ምሓዝ ቦታ ምስ ተዓወተ ደረጃ ክፍሊት ተኸተሉ።',
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildInvalidBookingView(ThemeData theme, AppLocalizations? l10n) {
    final ColorScheme colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.event_seat_outlined, size: 56, color: colors.error),
            const SizedBox(height: 14),
            Text(
              _tr(
                l10n,
                en: 'Invalid seat or trip selection',
                am: 'የተሳሳተ የጉዞ ወይም የመቀመጫ ምርጫ',
                om: 'Filannoon imalaa ykn teessoo sirrii miti',
                ti: 'ዘይቅኑዕ ምርጫ ጉዕዞ ወይ መናበሪ',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _tr(
                l10n,
                en: 'Go back and select valid seats before continuing.',
                am: 'ከመቀጠልዎ በፊት ተመልሰው ትክክለኛ መቀመጫዎችን ይምረጡ።',
                om: "Itti fufuu keessanii dura duubatti deebi'aatii teessoo sirrii filadhaa.",
                ti: 'ቅድሚ ምቕጻልኩም ተመሊስኩም ቅኑዕ መናበሪታት ምረጹ።',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back),
              label: Text(
                _tr(
                  l10n,
                  en: 'Back to Seat Selection',
                  am: 'ወደ መቀመጫ መምረጫ ይመለሱ',
                  om: "Gara Filannoo Teessootti Deebi'aa",
                  ti: 'ናብ ምርጫ መናበሪ ተመለሱ',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressHeader(ThemeData theme, AppLocalizations? l10n) {
    return Semantics(
      label: _tr(
        l10n,
        en: 'Booking process, step 2 of 3: passenger information',
        am: 'የቦታ ማስያዝ ሂደት፣ ከ3 ደረጃ 2ኛው፡ የተሳፋሪ መረጃ',
        om: 'Adeemsa qabiinsaa, tarkaanfii 2ffaa kan 3 keessaa: odeeffannoo imaltootaa',
        ti: 'መስርሕ ምሓዝ ቦታ፣ ካብ 3 ደረጃ 2ይ፡ ሓበሬታ ተጓዓዚ',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _tr(
              l10n,
              en: 'Complete your booking',
              am: 'ቦታ ማስያዝዎን ያጠናቅቁ',
              om: 'Qabiinsa keessan xumuraa',
              ti: 'ምሓዝ ቦታኹም ዛዝሙ',
            ),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _tr(
              l10n,
              en: 'Confirm your trip and provide passenger details.',
              am: 'ጉዞዎን ያረጋግጡ እና የተሳፋሪውን መረጃ ያስገቡ።',
              om: 'Imala keessan mirkaneessaa odeeffannoo imaltootaa kennaa.',
              ti: 'ጉዕዞኹም ኣረጋግጹ እሞ ዝርዝር ሓበሬታ ተጓዓዚ ሃቡ።',
            ),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          const LinearProgressIndicator(value: 2 / 3),
          const SizedBox(height: 8),
          Text(
            _tr(
              l10n,
              en: 'Step 2 of 3 · Passenger details',
              am: 'ደረጃ 2 ከ 3 · የተሳፋሪ ዝርዝር',
              om: 'Tarkaanfii 2ffaa kan 3 · Odeeffannoo imaltootaa',
              ti: 'ደረጃ 2 ካብ 3 · ዝርዝር ተጓዓዚ',
            ),
            style: theme.textTheme.labelMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeading(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final ColorScheme colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, color: colors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTripCard(ThemeData theme, AppLocalizations? l10n) {
    final ColorScheme colors = theme.colorScheme;

    final List<String> labels = widget.selectedSeatLabels.length == _seatCount
        ? widget.selectedSeatLabels
        : List<String>.generate(
            _seatCount,
            (int index) =>
                '${_tr(l10n, en: 'Seat', am: 'መቀመጫ', om: 'Teessoo', ti: 'መናበሪ')} ${index + 1}',
          );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.directions_bus_outlined, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.tripTitle,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.trip_origin, size: 20, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _tr(l10n, en: 'From', am: 'ከ', om: 'Irraa', ti: 'ካብ'),
                        style: theme.textTheme.labelMedium,
                      ),
                      Text(
                        widget.origin,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(Icons.location_on_outlined, size: 20, color: colors.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _tr(l10n, en: 'To', am: 'ወደ', om: 'Gara', ti: 'ናብ'),
                        style: theme.textTheme.labelMedium,
                      ),
                      Text(
                        widget.destination,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: <Widget>[
                Icon(
                  Icons.schedule_outlined,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${_tr(l10n, en: 'Departure', am: 'የመነሻ ሰዓት', om: 'Yeroo ka\'umsaa', ti: 'ሰዓት ምብጋስ')}: ${_formatDateTime(widget.departureAt)}',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${_tr(l10n, en: 'Selected seats', am: 'የተመረጡ መቀመጫዎች', om: 'Teessoo filatame', ti: 'ዝተመርጹ መናበሪታት')} ($_seatCount)',
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: labels
                  .map(
                    (String label) => Chip(
                      avatar: const Icon(Icons.event_seat, size: 18),
                      label: Text(label),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPassengerFields(AppLocalizations? l10n) {
    return Column(
      children: <Widget>[
        TextFormField(
          controller: _passengerNameController,
          enabled: !_isSubmitting,
          maxLength: 120,
          keyboardType: TextInputType.name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const <String>[AutofillHints.name],
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.deny(_digitPattern),
          ],
          decoration: InputDecoration(
            labelText: _tr(
              l10n,
              en: 'Passenger full name *',
              am: 'የተሳፋሪ ሙሉ ስም *',
              om: 'Maqaa guutuu imaltootaa *',
              ti: 'ምሉእ ስም ተጓዓዚ *',
            ),
            hintText: _tr(
              l10n,
              en: 'e.g. Abebe Kebede',
              am: 'ለምሳሌ አበበ ከበደ',
              om: 'fkn. Abebe Kebede',
              ti: 'ንኣብነት ኣበበ ከበደ',
            ),
            prefixIcon: const Icon(Icons.person_outline),
            border: const OutlineInputBorder(),
          ),
          validator: (String? value) => _validateName(value, l10n),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _passengerPhoneController,
          enabled: !_isSubmitting,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          autofillHints: const <String>[AutofillHints.telephoneNumber],
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s()-]')),
            LengthLimitingTextInputFormatter(16),
          ],
          decoration: InputDecoration(
            labelText: _tr(
              l10n,
              en: 'Phone number *',
              am: 'ስልክ ቁጥር *',
              om: 'Lakkoofsa bilbilaa *',
              ti: 'ቁጽሪ ስልኪ *',
            ),
            hintText: _tr(
              l10n,
              en: '0912345678 or +251912345678',
              am: '0912345678 ወይም +251912345678',
              om: '0912345678 ykn +251912345678',
              ti: '0912345678 ወይ +251912345678',
            ),
            helperText: _tr(
              l10n,
              en: 'Used for booking updates and assistance.',
              am: 'ለቦታ ማስያዝ ዝማኔዎች እና እርዳታ ይውላል።',
              om: "Odeeffannoo qabiinsaafi gargaarsaaf ni gargaara.",
              ti: 'ንሓበሬታ ምሓዝ ቦታን ሓገዝን ይጠቅም።',
            ),
            prefixIcon: const Icon(Icons.phone_outlined),
            border: const OutlineInputBorder(),
          ),
          validator: (String? value) => _validatePhone(value, l10n),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _passengerEmailController,
          enabled: !_isSubmitting,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          autofillHints: const <String>[AutofillHints.email],
          inputFormatters: <TextInputFormatter>[
            LengthLimitingTextInputFormatter(254),
          ],
          onFieldSubmitted: (_) => _submitBooking(),
          decoration: InputDecoration(
            labelText: _tr(
              l10n,
              en: 'Email address (optional)',
              am: 'የኢሜይል አድራሻ (አማራጭ)',
              om: 'Teessoo iimeelii (filannoo)',
              ti: 'ኣድራሻ ኢመይል (ኣማራጺ)',
            ),
            prefixIcon: const Icon(Icons.email_outlined),
            border: const OutlineInputBorder(),
          ),
          validator: (String? value) => _validateEmail(value, l10n),
        ),
      ],
    );
  }

  Widget _buildFareCard(ThemeData theme, AppLocalizations? l10n) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: <Widget>[
            _FareRow(
              label: _tr(
                l10n,
                en: 'Fare per seat',
                am: 'የአንድ መቀመጫ ዋጋ',
                om: 'Gatii teessoo tokkoo',
                ti: 'ዋጋ ሓደ መናበሪ',
              ),
              value: _farePerSeatLabel(l10n),
            ),
            const SizedBox(height: 10),
            _FareRow(
              label: _tr(
                l10n,
                en: 'Number of seats',
                am: 'የመቀመጫዎች ብዛት',
                om: 'Baay\'ina teessoo',
                ti: 'ብዝሒ መናበሪታት',
              ),
              value: '$_seatCount',
            ),
            const SizedBox(height: 10),
            _FareRow(
              label: _tr(
                l10n,
                en: 'Subtotal',
                am: 'ንዑስ ድምር',
                om: 'Ida\'ama xiqqaa',
                ti: 'ንኡስ ድምር',
              ),
              value: _formatMoney(_subtotal),
            ),
            if (widget.serviceFee > 0) ...<Widget>[
              const SizedBox(height: 10),
              _FareRow(
                label: _tr(
                  l10n,
                  en: 'Service fee',
                  am: 'የአገልግሎት ክፍያ',
                  om: 'Kaffaltii tajaajilaa',
                  ti: 'ክፍሊት ኣገልግሎት',
                ),
                value: _formatMoney(widget.serviceFee),
              ),
            ],
            if (widget.discountAmount > 0) ...<Widget>[
              const SizedBox(height: 10),
              _FareRow(
                label: _tr(
                  l10n,
                  en: 'Discount',
                  am: 'ቅናሽ',
                  om: 'Hir\'isa',
                  ti: 'ቅናሽ',
                ),
                value: '-${_formatMoney(widget.discountAmount)}',
              ),
            ],
            const Divider(height: 24),
            _FareRow(
              label: _tr(
                l10n,
                en: 'Estimated total',
                am: 'የተገመተ ጠቅላላ ክፍያ',
                om: 'Kaffaltii waliigalaa tilmaamame',
                ti: 'ዝተገመተ ጠቕላላ ክፍሊት',
              ),
              value: _formatMoney(_estimatedTotal),
              isTotal: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImportantNotice(ThemeData theme, AppLocalizations? l10n) {
    final ColorScheme colors = theme.colorScheme;

    return Card(
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.info_outline, color: colors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _tr(
                  l10n,
                  en: 'Seat availability and final fare are verified on the server when your booking request is submitted.',
                  am: 'የመቀመጫ ክፍትነት እና የመጨረሻ ዋጋ የቦታ ማስያዝ ጥያቄዎ ሲቀርብ በሰርቨር ይረጋገጣሉ።',
                  om: "Argameen teessoofi gatiin dhumaa yeroo gaaffiin qabiinsaa keessanii dhiyaatu sarvariirratti ni mirkanaa'u.",
                  ti: 'ምህላው መናበሪን መወዳእታ ዋጋን ሕቶ ምሓዝ ቦታኹም ምስ ቀረበ ኣብ ሰርቨር ይረጋገጹ።',
                ),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(ThemeData theme, AppLocalizations? l10n) {
    final ColorScheme colors = theme.colorScheme;

    return Card(
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.error_outline, color: colors.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _tr(
                      l10n,
                      en: 'Unable to submit booking',
                      am: 'ቦታ ማስያዝ አልተሳካም',
                      om: 'Qabiinsa galchuu hin dandeenye',
                      ti: 'ምሓዝ ቦታ ኣይተኻእለን',
                    ),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onErrorContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _errorMessage!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuccessView(ThemeData theme, AppLocalizations? l10n) {
    final BookingSubmissionResult result = _bookingResult!;
    final ColorScheme colors = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        const SizedBox(height: 12),
        Icon(Icons.check_circle_outline, size: 64, color: colors.primary),
        const SizedBox(height: 16),
        Text(
          _tr(
            l10n,
            en: 'Booking request submitted',
            am: 'የቦታ ማስያዝ ጥያቄ ቀርቧል',
            om: 'Gaaffiin qabiinsaa dhiyaateera',
            ti: 'ሕቶ ምሓዝ ቦታ ቀሪቡ ኣሎ',
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          result.message?.trim().isNotEmpty == true
              ? result.message!.trim()
              : _tr(
                  l10n,
                  en: 'Your booking request has been processed.',
                  am: 'የቦታ ማስያዝ ጥያቄዎ ተቀባይነት አግኝቷል።',
                  om: 'Gaaffiin qabiinsaa keessanii keessummaa\'eera.',
                  ti: 'ሕቶ ምሓዝ ቦታኹም ተቐባልነት ረኺቡ ኣሎ።',
                ),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: <Widget>[
                _FareRow(
                  label: _tr(
                    l10n,
                    en: 'Booking ID',
                    am: 'የቦታ ማስያዝ መለያ',
                    om: 'Eenyummaa qabiinsaa',
                    ti: 'መለለዪ ምሓዝ ቦታ',
                  ),
                  value: result.bookingId,
                ),
                if (result.reference != null &&
                    result.reference!.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  _FareRow(
                    label: _tr(
                      l10n,
                      en: 'Reference',
                      am: 'ማጣቀሻ',
                      om: 'Wabii',
                      ti: 'መወከሲ',
                    ),
                    value: result.reference!.trim(),
                  ),
                ],
                const SizedBox(height: 10),
                _FareRow(
                  label: _tr(
                    l10n,
                    en: 'Status',
                    am: 'ሁኔታ',
                    om: 'Haala',
                    ti: 'ኩነታት',
                  ),
                  value: result.status,
                ),
                const SizedBox(height: 10),
                _FareRow(
                  label: _tr(
                    l10n,
                    en: 'Passenger',
                    am: 'ተሳፋሪ',
                    om: 'Imalaa',
                    ti: 'ተጓዓዚ',
                  ),
                  value: _passengerNameController.text.trim(),
                ),
                const SizedBox(height: 10),
                _FareRow(
                  label: _tr(
                    l10n,
                    en: 'Phone',
                    am: 'ስልክ',
                    om: 'Bilbila',
                    ti: 'ስልኪ',
                  ),
                  value: _passengerPhoneController.text.trim(),
                ),
                const Divider(height: 24),
                _FareRow(
                  label: _tr(
                    l10n,
                    en: 'Estimated total',
                    am: 'የተገመተ ጠቅላላ ክፍያ',
                    om: 'Kaffaltii waliigalaa tilmaamame',
                    ti: 'ዝተገመተ ጠቕላላ ክፍሊት',
                  ),
                  value: _formatMoney(_estimatedTotal),
                  isTotal: true,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: () => _handleProceedToPayment(result),
            icon: const Icon(Icons.payment),
            label: Text(
              _tr(
                l10n,
                en: 'Proceed to Payment',
                am: 'ወደ ክፍያ ይቀጥሉ',
                om: 'Gara Kaffaltiitti Itti Fufaa',
                ti: 'ናብ ክፍሊት ቀጽሉ',
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FareRow extends StatelessWidget {
  const _FareRow({
    required this.label,
    required this.value,
    this.isTotal = false,
  });

  final String label;
  final String value;
  final bool isTotal;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? style = isTotal
        ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)
        : theme.textTheme.bodyMedium;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: Text(label, style: style)),
        const SizedBox(width: 16),
        Flexible(
          child: Text(value, style: style, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}
