library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../l10n/app_localizations.dart';
import '../main.dart' show AppLanguageController;
import 'tickets_screen.dart';

/// SmartTrip Ethiopia payment screen.
///
/// This screen collects the passenger's payment-method selection and
/// submits a PaymentRequest to an injected payment service.
///
/// Security:
/// - Does not store card numbers, PINs, or OTPs.
/// - Does not mark a payment as paid locally.
/// - Requires a real backend/payment-provider integration to process money.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen({
    super.key,
    required this.bookingId,
    required this.origin,
    required this.destination,
    required this.departureDate,
    required this.seatNumbers,
    required this.baseFare,
    this.serviceFee = 0,
    this.ticketNumber,
    this.bookingReference,
    this.passengerName,
    this.operatorName,
    this.onPay,
    this.onPaymentCompleted,
    this.onStartTrip,
  });

  final String bookingId;
  final String origin;
  final String destination;
  final DateTime departureDate;
  final List<String> seatNumbers;
  final double baseFare;
  final double serviceFee;
  final String? ticketNumber;
  final String? bookingReference;
  final String? passengerName;
  final String? operatorName;

  /// Connect this callback to your FastAPI payment service.
  ///
  /// It must return a result based on the verified backend response.
  /// If no callback is provided, payment submission is disabled.
  final Future<PaymentResult> Function(PaymentRequest request)? onPay;

  /// Called only when the injected service reports a successful result.
  ///
  /// Ensure the service treats success as confirmed by the backend/provider.
  final ValueChanged<PaymentResult>? onPaymentCompleted;

  /// Optional callback invoked when the user taps Start Trip inside TicketsScreen.
  final Future<SmartTripTicket?> Function(SmartTripTicket ticket)? onStartTrip;

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

enum SmartTripPaymentMethod { telebirr, cbeBirr, bankCard }

class EthiopianBank {
  const EthiopianBank({required this.code, required this.name});

  final String code;
  final String name;
}

const List<EthiopianBank> kEthiopianBanks = <EthiopianBank>[
  EthiopianBank(code: 'CBE', name: 'Commercial Bank of Ethiopia (CBE)'),
  EthiopianBank(code: 'AMH', name: 'Amhara Bank'),
  EthiopianBank(code: 'DASHEN', name: 'Dashen Bank'),
  EthiopianBank(code: 'AWASH', name: 'Awash Bank'),
  EthiopianBank(code: 'BOA', name: 'Bank of Abyssinia'),
  EthiopianBank(code: 'WEGAGEN', name: 'Wegagen Bank'),
  EthiopianBank(code: 'HIBRET', name: 'Hibret Bank'),
  EthiopianBank(code: 'ZEMEN', name: 'Zemen Bank'),
  EthiopianBank(code: 'COOP', name: 'Cooperative Bank of Oromia'),
  EthiopianBank(code: 'NIB', name: 'Nib International Bank'),
  EthiopianBank(code: 'LION', name: 'Lion International Bank'),
];

class PaymentRequest {
  const PaymentRequest({
    required this.bookingId,
    required this.amount,
    required this.currency,
    required this.method,
    this.phoneNumber,
    this.bankCode,
    this.bankName,
  });

  final String bookingId;
  final double amount;
  final String currency;
  final SmartTripPaymentMethod method;
  final String? phoneNumber;
  final String? bankCode;
  final String? bankName;
}

class PaymentResult {
  const PaymentResult({
    required this.success,
    required this.message,
    this.transactionReference,
  });

  final bool success;
  final String message;
  final String? transactionReference;
}

class _PaymentScreenState extends State<PaymentScreen> {
  static const Color _primary = Color(0xFF087F8C);
  static const Color _primaryDark = Color(0xFF07545B);
  static const Color _background = Color(0xFFF5F8FA);
  static const Color _textPrimary = Color(0xFF172B3A);
  static const Color _textSecondary = Color(0xFF71808D);
  static const Color _border = Color(0xFFE3EAEE);
  static const Color _success = Color(0xFF16845B);

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _phoneController = TextEditingController();

  SmartTripPaymentMethod _selectedMethod = SmartTripPaymentMethod.cbeBirr;
  EthiopianBank? _selectedBank = kEthiopianBanks.first;

  bool _isSubmitting = false;
  bool _acceptedTerms = false;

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

  double get _total => widget.baseFare + widget.serviceFee;

  bool get _requiresPhone => _selectedMethod != SmartTripPaymentMethod.bankCard;

  bool get _requiresBank => _selectedMethod == SmartTripPaymentMethod.bankCard;

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  String _methodName(SmartTripPaymentMethod method, AppLocalizations? l10n) {
    switch (method) {
      case SmartTripPaymentMethod.telebirr:
        return _tr(
          l10n,
          en: 'Telebirr',
          am: 'ቴሌብር',
          om: 'Telebirr',
          ti: 'ቴሌብር',
        );
      case SmartTripPaymentMethod.cbeBirr:
        return _tr(
          l10n,
          en: 'CBE Birr',
          am: 'ሲቢኢ ብር',
          om: 'CBE Birr',
          ti: 'ሲቢኢ ብር',
        );
      case SmartTripPaymentMethod.bankCard:
        return _tr(
          l10n,
          en: 'Bank card',
          am: 'የባንክ ካርድ',
          om: 'Kaardii baankii',
          ti: 'ካርድ ባንክ',
        );
    }
  }

  String _formatMoney(double amount) {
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

    return '${buffer.toString()}.${parts[1]} ETB';
  }

  String _formatDate(DateTime date) {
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

    final DateTime local = date.toLocal();
    final int hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final String minute = local.minute.toString().padLeft(2, '0');
    final String period = local.hour >= 12 ? 'PM' : 'AM';

    return '${local.day} ${months[local.month - 1]} ${local.year}'
        ' • $hour:$minute $period';
  }

  String? _validatePhone(String? value, AppLocalizations? l10n) {
    if (!_requiresPhone) return null;

    final String phone = (value ?? '').replaceAll(RegExp(r'[\s-]'), '');

    if (phone.isEmpty) {
      return _tr(
        l10n,
        en: 'Enter the wallet phone number.',
        am: 'የዋሌት ስልክ ቁጥር ያስገቡ።',
        om: 'Lakkoofsa bilbila wooleetii galchaa.',
        ti: 'ቁጽሪ ስልኪ ዋሌት ኣእትዉ።',
      );
    }

    // Accepts common Ethiopian local and +251 formats.
    final bool valid = RegExp(
      r'^(?:\+2519\d{8}|09\d{8}|9\d{8}|'
      r'\+2517\d{8}|07\d{8}|7\d{8})$',
    ).hasMatch(phone);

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

  String? _validateBank(EthiopianBank? bank, AppLocalizations? l10n) {
    if (!_requiresBank) return null;
    if (bank == null) {
      return _tr(
        l10n,
        en: 'Select an Ethiopian bank.',
        am: 'የኢትዮጵያ ባንክ ይምረጡ።',
        om: 'Baankii Itoophiyaa tokko filadhaa.',
        ti: 'ባንክ ኢትዮጵያ ምረጹ።',
      );
    }
    return null;
  }

  void _navigateToTickets(PaymentResult result, AppLocalizations? l10n) {
    final String ref =
        (widget.bookingReference != null &&
            widget.bookingReference!.trim().isNotEmpty)
        ? widget.bookingReference!.trim()
        : widget.bookingId;

    final String tktNo =
        (widget.ticketNumber != null && widget.ticketNumber!.trim().isNotEmpty)
        ? widget.ticketNumber!.trim()
        : 'TKT-$ref';

    final String methodLabel =
        _selectedMethod == SmartTripPaymentMethod.bankCard &&
            _selectedBank != null
        ? _selectedBank!.name
        : _methodName(_selectedMethod, l10n);

    final SmartTripTicket issuedTicket = SmartTripTicket(
      id: widget.bookingId,
      ticketNumber: tktNo,
      bookingReference: ref,
      origin: widget.origin.trim().isEmpty
          ? _tr(l10n, en: 'Departure', am: 'መነሻ', om: "Ka'umsa", ti: 'መበገሲ')
          : widget.origin.trim(),
      destination: widget.destination.trim().isEmpty
          ? _tr(l10n, en: 'Destination', am: 'መድረሻ', om: 'Gahumsa', ti: 'መበጽሒ')
          : widget.destination.trim(),
      departureAt: widget.departureDate,
      issuedAt: DateTime.now(),
      status: 'confirmed',
      passengerName: widget.passengerName,
      seatNumber: widget.seatNumbers.isEmpty
          ? null
          : widget.seatNumbers.join(', '),
      operatorName: widget.operatorName ?? 'SmartTrip ($methodLabel)',
      fareAmount: _total,
      currency: 'ETB',
    );

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => TicketsScreen(
          ticketLoader: () async => <SmartTripTicket>[issuedTicket],
          onStartTrip: widget.onStartTrip,
        ),
      ),
    );
  }

  Future<void> _submitPayment() async {
    if (_isSubmitting) return;

    final AppLocalizations? l10n = AppLocalizations.of(context);

    if (widget.bookingId.trim().isEmpty ||
        widget.baseFare <= 0 ||
        widget.serviceFee < 0 ||
        _total <= 0) {
      _showMessage(
        _tr(
          l10n,
          en: 'The payment request contains invalid information.',
          am: 'የክፍያ ጥያቄው የተሳሳተ መረጃ ይዟል።',
          om: 'Gaaffiin kaffaltii odeeffannoo sirrii hin taane qaba.',
          ti: 'ሕቶ ክፍሊት ዘይቅኑዕ ሓበሬታ ሒዙ ኣሎ።',
        ),
      );
      return;
    }

    if (widget.onPay == null) {
      _showMessage(
        _tr(
          l10n,
          en: 'Payment service is not configured. Connect the FastAPI backend before accepting payments.',
          am: 'የክፍያ አገልግሎት አልተዋቀረም። ክፍያ ከመቀበልዎ በፊት FastAPI backend ያገናኙ።',
          om: "Tajaajilli kaffaltii hin qindaa'ine. Kaffaltii fudhachuu keessanii dura backend FastAPI walqabsiisaa.",
          ti: 'ኣገልግሎት ክፍሊት ኣይተወሃሃደን። ክፍሊት ቅድሚ ምቕባልኩም FastAPI backend ኣራኽቡ።',
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    if (!_acceptedTerms) {
      _showMessage(
        _tr(
          l10n,
          en: 'Please confirm that you have reviewed the payment details.',
          am: 'እባክዎ የክፍያ ዝርዝሮችን መከለስዎን ያረጋግጡ።',
          om: 'Maaloo bal\'ina kaffaltii ilaaluu keessan mirkaneessaa.',
          ti: 'በጃኹም ዝርዝር ክፍሊት ምርኣይኩም ኣረጋግጹ።',
        ),
      );
      return;
    }

    final String phone = _phoneController.text.trim();

    final PaymentRequest request = PaymentRequest(
      bookingId: widget.bookingId.trim(),
      amount: _total,
      currency: 'ETB',
      method: _selectedMethod,
      phoneNumber: _requiresPhone ? phone : null,
      bankCode: _requiresBank ? _selectedBank?.code : null,
      bankName: _requiresBank ? _selectedBank?.name : null,
    );

    setState(() => _isSubmitting = true);

    try {
      final PaymentResult result = await widget.onPay!(request);

      if (!mounted) return;

      final AppLocalizations? currentL10n = AppLocalizations.of(context);

      if (result.success) {
        widget.onPaymentCompleted?.call(result);

        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (BuildContext dialogContext) => AlertDialog(
            icon: const Icon(
              Icons.check_circle_rounded,
              color: _success,
              size: 56,
            ),
            title: Text(
              _tr(
                currentL10n,
                en: 'Payment confirmed',
                am: 'ክፍያ ተረጋግጧል',
                om: 'Kaffaltiin mirkanaa\'eera',
                ti: 'ክፍሊት ተረጋጊጹ',
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(result.message, textAlign: TextAlign.center),
                if (result.transactionReference != null &&
                    result.transactionReference!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    _tr(
                      currentL10n,
                      en: 'Transaction reference',
                      am: 'የግብይት ማጣቀሻ',
                      om: 'Wabii daddabarsaa',
                      ti: 'መወከሲ ዕድጊት',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    result.transactionReference!,
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
            actions: <Widget>[
              FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                },
                child: Text(
                  _tr(
                    currentL10n,
                    en: 'View Tickets',
                    am: 'ትኬቶችን ይመልከቱ',
                    om: 'Tikeetota Ilaalaa',
                    ti: 'ትኬታት ርኣዩ',
                  ),
                ),
              ),
            ],
          ),
        );

        if (!mounted) return;
        _navigateToTickets(result, AppLocalizations.of(context));
      } else {
        _showMessage(result.message);
      }
    } catch (_) {
      if (!mounted) return;

      final AppLocalizations? errorL10n = AppLocalizations.of(context);
      _showMessage(
        _tr(
          errorL10n,
          en: 'We could not confirm the payment. Check your booking status before attempting another payment.',
          am: 'ክፍያውን ማረጋገጥ አልቻልንም። ሌላ ክፍያ ከመሞከርዎ በፊት የቦታ ማስያዝ ሁኔታዎን ያረጋግጡ።',
          om: "Kaffaltii mirkaneessuu hin dandeenye. Kaffaltii biraa yaaluun dura haala qabiinsa keessanii mirkaneessaa.",
          ti: 'ክፍሊት ምርጋጽ ኣይከኣልናን። ካልእ ክፍሊት ቅድሚ ምፍታንኩም ኩነታት ምሓዝ ቦታኹም ኣረጋግጹ።',
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  BoxDecoration _cardDecoration() {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _border),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.03),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        foregroundColor: _textPrimary,
        elevation: 0,
        centerTitle: false,
        title: Text(
          _tr(
            l10n,
            en: 'Secure checkout',
            am: 'ደህንነቱ የተጠበቀ ክፍያ',
            om: 'Kaffaltii nageenya qabu',
            ti: 'ውሑስ ክፍሊት',
          ),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[_buildAppBarLanguageAction(l10n)],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Form(
              key: _formKey,
              child: Column(
                children: <Widget>[
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _buildSecurityBanner(l10n),
                          const SizedBox(height: 24),
                          _buildSectionHeading(
                            _tr(
                              l10n,
                              en: 'Your trip',
                              am: 'የእርስዎ ጉዞ',
                              om: 'Imala keessanii',
                              ti: 'ናትኩም ጉዕዞ',
                            ),
                            _tr(
                              l10n,
                              en: 'Review your booking before paying.',
                              am: 'ከመክፈልዎ በፊት የቦታ ማስያዝ ዝርዝርዎን ይከልሱ።',
                              om: 'Kaffaluu keessanii dura qabiinsa keessan ilaalaa.',
                              ti: 'ቅድሚ ምኽፋልኩም ምሓዝ ቦታኹም ርኣዩ።',
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildBookingCard(l10n),
                          const SizedBox(height: 26),
                          _buildSectionHeading(
                            _tr(
                              l10n,
                              en: 'Payment method',
                              am: 'የክፍያ ዘዴ',
                              om: 'Mala kaffaltii',
                              ti: 'ኣገባብ ክፍሊት',
                            ),
                            _tr(
                              l10n,
                              en: 'Choose how you want to pay.',
                              am: 'እንዴት መክፈል እንደሚፈልጉ ይምረጡ።',
                              om: 'Akkamitti kaffaluu akka barbaaddan filadhaa.',
                              ti: 'ከመይ ክትከፍሉ ከም እትደልዩ ምረጹ።',
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildPaymentMethods(l10n),
                          if (_requiresPhone) ...<Widget>[
                            const SizedBox(height: 20),
                            _buildPhoneField(l10n),
                          ],
                          if (_requiresBank) ...<Widget>[
                            const SizedBox(height: 20),
                            _buildBankSelector(l10n),
                          ],
                          const SizedBox(height: 26),
                          _buildPriceBreakdown(l10n),
                          const SizedBox(height: 20),
                          _buildConfirmationCheckbox(l10n),
                          const SizedBox(height: 14),
                          _buildPaymentDisclaimer(l10n),
                        ],
                      ),
                    ),
                  ),
                  _buildBottomAction(l10n),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSecurityBanner(AppLocalizations? l10n) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFE6F5F1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFD2EBE4)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.verified_user_rounded, color: _success, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _tr(
                    l10n,
                    en: 'Secure payment process',
                    am: 'ደህንነቱ የተጠበቀ የክፍያ ሂደት',
                    om: 'Adeemsa kaffaltii nageenya qabu',
                    ti: 'ውሑስ መስርሕ ክፍሊት',
                  ),
                  style: const TextStyle(
                    color: _textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _tr(
                    l10n,
                    en: 'Your payment must be verified by the payment provider before your booking is marked as paid.',
                    am: 'ቦታ ማስያዝዎ እንደተከፈለ ከመመዝገቡ በፊት ክፍያዎ በክፍያ አቅራቢው መረጋገጥ አለበት።',
                    om: "Qabiinsi keessan akka kaffalametti galmaa'uun dura kaffaltiin keessan dhiyeessaa kaffaltiin mirkanaa'uu qaba.",
                    ti: 'ምሓዝ ቦታኹም ከም እተኸፍለ ቅድሚ ምምዝጋቡ ክፍሊትኩም ብኣቕራቢ ክፍሊት ክረጋገጽ ኣለዎ።',
                  ),
                  style: const TextStyle(
                    color: _textSecondary,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeading(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(
            color: _textPrimary,
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          subtitle,
          style: const TextStyle(
            color: _textSecondary,
            fontSize: 13,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildBookingCard(AppLocalizations? l10n) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFFE6F4F3),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.directions_bus_rounded,
                  color: _primary,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'SmartTrip Ethiopia',
                      style: TextStyle(
                        color: _textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _tr(
                        l10n,
                        en: 'Passenger booking',
                        am: 'የተሳፋሪ ቦታ ማስያዝ',
                        om: 'Qabiinsa imaltootaa',
                        ti: 'ምሓዝ ቦታ ተጓዓዚ',
                      ),
                      style: const TextStyle(
                        color: _textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.receipt_long_rounded, color: _primary),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Column(
                children: <Widget>[
                  const Icon(
                    Icons.radio_button_checked_rounded,
                    color: _primary,
                    size: 19,
                  ),
                  Container(width: 2, height: 34, color: _border),
                  const Icon(
                    Icons.location_on_rounded,
                    color: Color(0xFFE99C35),
                    size: 20,
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _tr(l10n, en: 'FROM', am: 'ከ', om: 'IRRAA', ti: 'ካብ'),
                      style: const TextStyle(
                        color: _textSecondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.origin.trim().isEmpty
                          ? _tr(
                              l10n,
                              en: 'Departure',
                              am: 'መነሻ',
                              om: "Ka'umsa",
                              ti: 'መበገሲ',
                            )
                          : widget.origin.trim(),
                      style: const TextStyle(
                        color: _textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 19),
                    Text(
                      _tr(l10n, en: 'TO', am: 'ወደ', om: 'GARAA', ti: 'ናብ'),
                      style: const TextStyle(
                        color: _textSecondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.destination.trim().isEmpty
                          ? _tr(
                              l10n,
                              en: 'Destination',
                              am: 'መድረሻ',
                              om: 'Gahumsa',
                              ti: 'መበጽሒ',
                            )
                          : widget.destination.trim(),
                      style: const TextStyle(
                        color: _textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 30, color: _border),
          _detailRow(
            Icons.calendar_month_rounded,
            _tr(
              l10n,
              en: 'Departure',
              am: 'የመነሻ ሰዓት',
              om: "Sa'aatii ka'umsaa",
              ti: 'ሰዓት መበገሲ',
            ),
            _formatDate(widget.departureDate),
          ),
          const SizedBox(height: 13),
          _detailRow(
            Icons.event_seat_rounded,
            _tr(
              l10n,
              en: 'Seats',
              am: 'መቀመጫዎች',
              om: 'Teessoowwan',
              ti: 'መናበሪታት',
            ),
            widget.seatNumbers.isEmpty
                ? _tr(
                    l10n,
                    en: 'Not specified',
                    am: 'አልተገለጸም',
                    om: 'Hin ibsamne',
                    ti: 'ኣይተገልጸን',
                  )
                : widget.seatNumbers.join(', '),
          ),
          const SizedBox(height: 13),
          _detailRow(
            Icons.confirmation_number_outlined,
            _tr(
              l10n,
              en: 'Booking ID',
              am: 'የቦታ ማስያዝ መለያ',
              om: 'ID qabiinsaa',
              ti: 'መለለዪ ምሓዝ ቦታ',
            ),
            widget.bookingId,
          ),
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, color: _textSecondary, size: 18),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: _textSecondary, fontSize: 12),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: _textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentMethods(AppLocalizations? l10n) {
    return Column(
      children: <Widget>[
        _paymentMethodTile(
          method: SmartTripPaymentMethod.telebirr,
          title: _methodName(SmartTripPaymentMethod.telebirr, l10n),
          subtitle: _tr(
            l10n,
            en: 'Pay using your mobile wallet',
            am: 'በሞባይል ዋሌትዎ ይክፈሉ',
            om: 'Wooleetii mobaayilaa keessaniin kaffalaa',
            ti: 'ብሞባይል ዋሌትኩም ክፈሉ',
          ),
          icon: Icons.phone_android_rounded,
          color: const Color(0xFF087F8C),
        ),
        const SizedBox(height: 11),
        _paymentMethodTile(
          method: SmartTripPaymentMethod.cbeBirr,
          title: _methodName(SmartTripPaymentMethod.cbeBirr, l10n),
          subtitle: _tr(
            l10n,
            en: 'Pay using your CBE Birr wallet',
            am: 'በሲቢኢ ብር ዋሌትዎ ይክፈሉ',
            om: 'Wooleetii CBE Birr keessaniin kaffalaa',
            ti: 'ብሲቢኢ ብር ዋሌትኩም ክፈሉ',
          ),
          icon: Icons.account_balance_wallet_rounded,
          color: const Color(0xFF2771B8),
        ),
        const SizedBox(height: 11),
        _paymentMethodTile(
          method: SmartTripPaymentMethod.bankCard,
          title: _methodName(SmartTripPaymentMethod.bankCard, l10n),
          subtitle: _tr(
            l10n,
            en: 'Select an Ethiopian bank for checkout',
            am: 'ለክፍያ የኢትዮጵያ ባንክ ይምረጡ',
            om: 'Kaffaltiif baankii Itoophiyaa filadhaa',
            ti: 'ንክፍሊት ባንክ ኢትዮጵያ ምረጹ',
          ),
          icon: Icons.credit_card_rounded,
          color: const Color(0xFF5A52D5),
        ),
      ],
    );
  }

  Widget _paymentMethodTile({
    required SmartTripPaymentMethod method,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    final bool selected = _selectedMethod == method;

    return InkWell(
      onTap: _isSubmitting
          ? null
          : () {
              setState(() => _selectedMethod = method);
              _formKey.currentState?.validate();
            },
      borderRadius: BorderRadius.circular(18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? _primary : _border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      color: _textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(color: _textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? _primary : _textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneField(AppLocalizations? l10n) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _tr(
              l10n,
              en: 'Wallet phone number',
              am: 'የዋሌት ስልክ ቁጥር',
              om: 'Lakkoofsa bilbila wooleetii',
              ti: 'ቁጽሪ ስልኪ ዋሌት',
            ),
            style: const TextStyle(
              color: _textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phoneController,
            enabled: !_isSubmitting,
            keyboardType: TextInputType.phone,
            validator: (String? v) => _validatePhone(v, l10n),
            decoration: InputDecoration(
              hintText: '09XX XXX XXX or +251 9XX XXX XXX',
              prefixIcon: const Icon(Icons.phone_rounded),
              filled: true,
              fillColor: _background,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _border),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBankSelector(AppLocalizations? l10n) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _tr(
              l10n,
              en: 'Ethiopian bank',
              am: 'የኢትዮጵያ ባንክ',
              om: 'Baankii Itoophiyaa',
              ti: 'ባንክ ኢትዮጵያ',
            ),
            style: const TextStyle(
              color: _textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<EthiopianBank>(
            initialValue: _selectedBank,
            isExpanded: true,
            validator: (EthiopianBank? v) => _validateBank(v, l10n),
            items: kEthiopianBanks
                .map(
                  (EthiopianBank bank) => DropdownMenuItem<EthiopianBank>(
                    value: bank,
                    child: Text(bank.name, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: _isSubmitting
                ? null
                : (EthiopianBank? bank) => setState(() => _selectedBank = bank),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.account_balance_rounded),
              filled: true,
              fillColor: _background,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _border),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceBreakdown(AppLocalizations? l10n) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        children: <Widget>[
          _priceRow(
            _tr(
              l10n,
              en: 'Base fare',
              am: 'መሰረታዊ ክፍያ',
              om: 'Kaffaltii bu\'uuraa',
              ti: 'መሰረታዊ ክፍሊት',
            ),
            _formatMoney(widget.baseFare),
          ),
          const SizedBox(height: 10),
          _priceRow(
            _tr(
              l10n,
              en: 'Service fee',
              am: 'የአገልግሎት ክፍያ',
              om: 'Kaffaltii tajaajilaa',
              ti: 'ክፍሊት ኣገልግሎት',
            ),
            _formatMoney(widget.serviceFee),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: _border),
          ),
          _priceRow(
            _tr(
              l10n,
              en: 'Total',
              am: 'ጠቅላላ ክፍያ',
              om: 'Ida\'ama',
              ti: 'ጠቕላላ ክፍሊት',
            ),
            _formatMoney(_total),
            isTotal: true,
          ),
        ],
      ),
    );
  }

  Widget _priceRow(String label, String value, {bool isTotal = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            color: isTotal ? _textPrimary : _textSecondary,
            fontSize: isTotal ? 16 : 14,
            fontWeight: isTotal ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: isTotal ? _primaryDark : _textPrimary,
            fontSize: isTotal ? 18 : 14,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _buildConfirmationCheckbox(AppLocalizations? l10n) {
    return InkWell(
      onTap: _isSubmitting
          ? null
          : () => setState(() => _acceptedTerms = !_acceptedTerms),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: <Widget>[
            Checkbox(
              value: _acceptedTerms,
              activeColor: _primary,
              onChanged: _isSubmitting
                  ? null
                  : (bool? v) => setState(() => _acceptedTerms = v ?? false),
            ),
            Expanded(
              child: Text(
                _tr(
                  l10n,
                  en: 'I have reviewed my trip, seats, and payment amount.',
                  am: 'ጉዞዬን፣ መቀመጫዎቼን እና የክፍያ መጠኑን ከልሼአለሁ።',
                  om: 'Imala, teessoofi hamma kaffaltii koo ilaaleera.',
                  ti: 'ጉዕዞይ፡ መናበሪታተይን መጠን ክፍሊትን ርእየ ኣለኹ።',
                ),
                style: const TextStyle(color: _textSecondary, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentDisclaimer(AppLocalizations? l10n) {
    return Text(
      _tr(
        l10n,
        en: 'Payments are processed only through your configured backend payment integration.',
        am: 'ክፍያዎች የሚስተናገዱት በተዋቀረው የbackend የክፍያ ውህደት ብቻ ነው።',
        om: "Kaffaltiin kan raawwatamu walqabsiisa kaffaltii backend qindaa'e qofaan.",
        ti: 'ክፍሊታት ብዝተወሃሃደ ውህደት ክፍሊት backend ጥራሕ ይስርሑ።',
      ),
      textAlign: TextAlign.center,
      style: const TextStyle(color: _textSecondary, fontSize: 12, height: 1.5),
    );
  }

  Widget _buildBottomAction(AppLocalizations? l10n) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 54,
        child: ElevatedButton(
          onPressed: _isSubmitting ? null : _submitPayment,
          style: ElevatedButton.styleFrom(
            backgroundColor: _primary,
            foregroundColor: Colors.white,
            disabledBackgroundColor: _primary.withValues(alpha: 0.45),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: _isSubmitting
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.3,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _tr(
                        l10n,
                        en: 'Processing...',
                        am: 'በማስኬድ ላይ...',
                        om: 'Hojjechaa jira...',
                        ti: 'ኣብ ምስራሕ...',
                      ),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                )
              : Text(
                  '${_tr(l10n, en: 'Pay', am: 'ይክፈሉ', om: 'Kaffalaa', ti: 'ክፈሉ')} • ${_formatMoney(_total)}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
        ),
      ),
    );
  }
}
