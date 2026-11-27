import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smarttrip_mobile/core/api_client.dart';

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  static const Color _primary = Color(0xFF155EEF);
  static const Color _navy = Color(0xFF102A56);
  static const Color _background = Color(0xFFF5F7FB);
  static const Color _textPrimary = Color(0xFF182230);
  static const Color _textSecondary = Color(0xFF667085);

  // Verify this address before publishing the application.
  static const String _supportEmail = 'support@smarttrip.et';

  final TextEditingController _searchController = TextEditingController();

  String _selectedCategory = 'All';
  String _searchQuery = '';

  final Map<int, bool> _feedback = <int, bool>{};

  static const List<String> _categories = <String>[
    'All',
    'Bookings',
    'Payments',
    'Tickets',
    'Account',
    'App issues',
  ];

  static const List<_SupportFaq> _faqs = <_SupportFaq>[
    _SupportFaq(
      id: 1,
      category: 'Bookings',
      question: 'How do I book a bus ticket?',
      answer:
          'Open Trips or Search Trips. Select your departure location, '
          'destination, travel date, and available trip. Review the bus, '
          'departure time, fare, and passenger details before proceeding. '
          'Follow the payment instructions if payment is required. Your '
          'booking is confirmed only when the app or server confirms it.',
      keywords: <String>['reserve', 'travel', 'destination', 'bus', 'trip'],
    ),
    _SupportFaq(
      id: 2,
      category: 'Bookings',
      question: 'How can I check my booking status?',
      answer:
          'Open My Bookings or My Trips, if available in your app version. '
          'Select your booking and check its status and reference number. '
          'If it is missing, refresh the screen and verify your account. '
          'Check whether your original booking succeeded before buying '
          'another ticket.',
      keywords: <String>['reservation', 'status', 'confirmation', 'reference'],
    ),
    _SupportFaq(
      id: 3,
      category: 'Bookings',
      question: 'What if a trip is unavailable?',
      answer:
          'Verify the departure location, destination, and travel date. '
          'Availability can change when seats are booked. Refresh the '
          'results and check alternatives. If the trip should be available, '
          'contact support with the route, date, and error details.',
      keywords: <String>['no trips', 'seats', 'route', 'unavailable'],
    ),
    _SupportFaq(
      id: 4,
      category: 'Payments',
      question: 'What if money is deducted but no ticket appears?',
      answer:
          'Do not immediately pay again. Keep your transaction reference, '
          'amount, date, time, and payment confirmation. Check your booking '
          'status and contact official support and your payment provider '
          'through verified channels. Never share your password, PIN, OTP, '
          'or full payment credentials.',
      keywords: <String>[
        'deducted',
        'failed payment',
        'missing ticket',
        'transaction',
        'money',
      ],
    ),
    _SupportFaq(
      id: 5,
      category: 'Payments',
      question: 'Why did my payment fail?',
      answer:
          'Possible causes include network problems, insufficient funds, '
          'a declined transaction, or an expired payment session. Check '
          'the payment provider’s message and verify the transaction status '
          'before retrying. If money was deducted, contact support first.',
      keywords: <String>['declined', 'error', 'network', 'payment problem'],
    ),
    _SupportFaq(
      id: 6,
      category: 'Tickets',
      question: 'Where can I find my electronic ticket?',
      answer:
          'After your booking is confirmed, open the relevant booking and '
          'look for ticket details or its reference number. Available '
          'features depend on your app version. If the ticket is missing, '
          'check the booking status before contacting support.',
      keywords: <String>['e-ticket', 'digital ticket', 'QR code', 'ticket'],
    ),
    _SupportFaq(
      id: 7,
      category: 'Tickets',
      question: 'What should I check before travelling?',
      answer:
          'Verify the passenger name, departure, destination, travel date, '
          'departure time, operator details, and booking status. Follow '
          'the operator’s instructions about boarding, identification, '
          'luggage, and arrival time. Report incorrect ticket details early.',
      keywords: <String>['boarding', 'passenger', 'travel date', 'departure'],
    ),
    _SupportFaq(
      id: 8,
      category: 'Account',
      question: 'What if I cannot sign in?',
      answer:
          'Check your internet connection and registered credentials. '
          'Update the app if necessary. If a password-reset feature is '
          'available, use the official process. Never share your password '
          'or verification code. Contact support if the issue continues.',
      keywords: <String>['login', 'password', 'sign in', 'authentication'],
    ),
    _SupportFaq(
      id: 9,
      category: 'Account',
      question: 'How can I protect my account?',
      answer:
          'Use a strong, unique password and secure your device. Never '
          'share passwords, PINs, OTPs, or payment credentials. Review '
          'available account activity and report suspicious behaviour '
          'through an official support channel.',
      keywords: <String>['security', 'privacy', 'password', 'fraud'],
    ),
    _SupportFaq(
      id: 10,
      category: 'App issues',
      question: 'Why is the app loading slowly?',
      answer:
          'Check that your internet connection is stable. Close and reopen '
          'the app and try again. If the issue continues, record the screen, '
          'action, and error message. Avoid reinstalling the app before '
          'checking whether local information could be lost.',
      keywords: <String>['slow', 'loading', 'internet', 'performance'],
    ),
    _SupportFaq(
      id: 11,
      category: 'App issues',
      question: 'What if the app closes unexpectedly?',
      answer:
          'Reopen the app and check the status of any booking or payment '
          'before repeating the operation. If the problem recurs, record '
          'your device model, Android version, screen, and steps that '
          'triggered the issue. Do not include passwords or private '
          'credentials when reporting it.',
      keywords: <String>['crash', 'close', 'Android', 'bug'],
    ),
  ];

  List<_SupportFaq> get _filteredFaqs {
    final String query = _searchQuery.trim().toLowerCase();

    return _faqs
        .where((_SupportFaq faq) {
          final bool matchesCategory =
              _selectedCategory == 'All' || faq.category == _selectedCategory;

          final String searchableText = <String>[
            faq.question,
            faq.answer,
            faq.category,
            ...faq.keywords,
          ].join(' ').toLowerCase();

          return matchesCategory &&
              (query.isEmpty || searchableText.contains(query));
        })
        .toList(growable: false);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<bool> _copyToClipboard(String value, String successMessage) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));

      if (!mounted) return false;

      _showMessage(successMessage);
      return true;
    } on PlatformException {
      if (mounted) {
        _showMessage('Could not copy the text. Please try again.');
      }
      return false;
    } catch (_) {
      if (mounted) {
        _showMessage('Could not copy the text. Please try again.');
      }
      return false;
    }
  }

  void _clearFilters() {
    _searchController.clear();

    setState(() {
      _searchQuery = '';
      _selectedCategory = 'All';
    });
  }

  void _showContactOptions() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 26),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                const SizedBox(height: 24),
                const Row(
                  children: <Widget>[
                    _IconSurface(
                      icon: Icons.support_agent_rounded,
                      background: Color(0xFFEAF1FF),
                      foreground: _primary,
                      size: 54,
                    ),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Contact support',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: _textPrimary,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'We are here to help with your journey.',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: _textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const Text(
                  'Email support',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _background,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE4E7EC)),
                  ),
                  child: Row(
                    children: <Widget>[
                      const Icon(Icons.email_outlined, color: _primary),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: SelectableText(
                          _supportEmail,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy support email',
                        onPressed: () async {
                          final bool copied = await _copyToClipboard(
                            _supportEmail,
                            'Support email copied.',
                          );

                          if (!copied || !sheetContext.mounted) return;

                          Navigator.of(sheetContext).pop();
                        },
                        icon: const Icon(Icons.copy_rounded, color: _primary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const _InformationNotice(
                  icon: Icons.info_outline_rounded,
                  text:
                      'Verify this address before publishing your app. '
                      'Never send passwords, PINs, or OTPs to support.',
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      foregroundColor: _primary,
                      side: const BorderSide(color: Color(0xFFD0D5DD)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showIssueGuidance() {
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          icon: const Icon(
            Icons.report_problem_outlined,
            size: 36,
            color: _primary,
          ),
          title: const Text('Report a problem'),
          content: const SingleChildScrollView(
            child: Text(
              'Prepare the following details:\n\n'
              '• Description of the problem\n'
              '• Screen where it occurred\n'
              '• Date and approximate time\n'
              '• Booking reference, if relevant\n'
              '• Error message, if shown\n\n'
              'Do not include passwords, OTPs, PINs, or full payment '
              'credentials.',
              style: TextStyle(height: 1.5),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _showContactOptions();
              },
              child: const Text('Contact support'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _recordFeedback(_SupportFaq faq, bool helpful) async {
    setState(() {
      _feedback[faq.id] = helpful;
    });

    try {
      final apiClient = ApiClient();
      await apiClient.post(
        '/feedback/',
        data: {
          'faq_id': faq.id,
          'category': faq.category,
          'question': faq.question,
          'helpful': helpful,
        },
      );

      if (!mounted) return;
      _showMessage(
        helpful
            ? 'Thank you for your feedback.'
            : 'Thank you. Contact support if you still need help.',
      );
    } catch (_) {
      if (!mounted) return;
      _showMessage('Could not send feedback. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<_SupportFaq> results = _filteredFaqs;
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double horizontalPadding = screenWidth < 360 ? 16 : 22;

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 20,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Help & Support',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: _textPrimary,
              ),
            ),
            SizedBox(height: 2),
            Text(
              'SmartTrip Ethiopia',
              style: TextStyle(fontSize: 11, color: _textSecondary),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              tooltip: 'Contact support',
              onPressed: _showContactOptions,
              icon: const Icon(
                Icons.support_agent_rounded,
                color: _primary,
                size: 27,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: CustomScrollView(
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
                child: _buildHero(),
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
                child: _buildSearch(),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  24,
                  horizontalPadding,
                  0,
                ),
                child: _buildSectionHeading(),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _buildCategorySelector(),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  18,
                  horizontalPadding,
                  0,
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      _searchQuery.isEmpty && _selectedCategory == 'All'
                          ? 'Popular questions'
                          : 'Search results',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: _textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${results.length} '
                      '${results.length == 1 ? 'article' : 'articles'}',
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
            if (results.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    20,
                    horizontalPadding,
                    0,
                  ),
                  child: _buildEmptyState(),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  12,
                  horizontalPadding,
                  0,
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((
                    BuildContext context,
                    int index,
                  ) {
                    final _SupportFaq faq = results[index];

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _buildFaqCard(faq),
                    );
                  }, childCount: results.length),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  22,
                  horizontalPadding,
                  26,
                ),
                child: _buildContactCard(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHero() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF1749A8),
            Color(0xFF155EEF),
            Color(0xFF3478F6),
          ],
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: _primary.withValues(alpha: 0.18),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -26,
            top: -36,
            child: _DecorativeCircle(
              size: 130,
              color: Colors.white.withValues(alpha: 0.07),
            ),
          ),
          Positioned(
            right: 36,
            bottom: -58,
            child: _DecorativeCircle(
              size: 115,
              color: Colors.white.withValues(alpha: 0.06),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.verified_user_outlined,
                      size: 15,
                      color: Colors.white,
                    ),
                    SizedBox(width: 7),
                    Text(
                      'SMARTTRIP HELP CENTER',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'How can we\nhelp you today?',
                style: TextStyle(
                  fontSize: 27,
                  height: 1.15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.6,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Find answers about your trips, bookings, '
                'tickets and payments.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: Colors.white.withValues(alpha: 0.88),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.search_rounded,
                    size: 19,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Search answers or choose a topic below',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.arrow_downward_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearch() {
    return TextField(
      controller: _searchController,
      onChanged: (String value) {
        setState(() {
          _searchQuery = value;
        });
      },
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search bookings, payments, tickets...',
        hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF98A2B3)),
        prefixIcon: const Icon(Icons.search_rounded, color: _primary, size: 23),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _searchQuery = '';
                  });
                },
                icon: const Icon(Icons.close_rounded),
              ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(17),
          borderSide: const BorderSide(color: Color(0xFFE4E7EC)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(17),
          borderSide: const BorderSide(color: Color(0xFFE4E7EC)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(17),
          borderSide: const BorderSide(color: _primary, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildSectionHeading() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Browse by topic',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w900,
            color: _textPrimary,
          ),
        ),
        SizedBox(height: 5),
        Text(
          'Choose a category to find relevant answers.',
          style: TextStyle(fontSize: 12, color: _textSecondary),
        ),
      ],
    );
  }

  Widget _buildCategorySelector() {
    return SizedBox(
      height: 43,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length,
        separatorBuilder: (BuildContext context, int index) =>
            const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          final String category = _categories[index];
          final bool selected = category == _selectedCategory;

          final IconData icon = switch (category) {
            'All' => Icons.grid_view_rounded,
            'Bookings' => Icons.event_available_rounded,
            'Payments' => Icons.account_balance_wallet_outlined,
            'Tickets' => Icons.confirmation_number_outlined,
            'Account' => Icons.person_outline_rounded,
            'App issues' => Icons.build_outlined,
            _ => Icons.help_outline_rounded,
          };

          return Semantics(
            button: true,
            selected: selected,
            label: '$category category',
            child: ChoiceChip(
              avatar: Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : _textSecondary,
              ),
              label: Text(category),
              selected: selected,
              showCheckmark: false,
              onSelected: (bool value) {
                if (!value) return;

                setState(() {
                  _selectedCategory = category;
                });
              },
              backgroundColor: Colors.white,
              selectedColor: _primary,
              side: BorderSide(
                color: selected ? _primary : const Color(0xFFE4E7EC),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : _textSecondary,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 5),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFaqCard(_SupportFaq faq) {
    final bool? feedback = _feedback[faq.id];

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEAECF0)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(
          dividerColor: Colors.transparent,
          splashColor: _primary.withValues(alpha: 0.04),
          highlightColor: Colors.transparent,
        ),
        child: ExpansionTile(
          key: PageStorageKey<String>('faq-${faq.id}'),
          tilePadding: const EdgeInsets.fromLTRB(15, 8, 14, 8),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          collapsedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          leading: _IconSurface(
            icon: _iconForCategory(faq.category),
            background: const Color(0xFFEEF4FF),
            foreground: _primary,
            size: 42,
          ),
          title: Text(
            faq.question,
            style: const TextStyle(
              fontSize: 13,
              height: 1.45,
              fontWeight: FontWeight.w700,
              color: _textPrimary,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              faq.category,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: _textSecondary,
              ),
            ),
          ),
          children: <Widget>[
            const Divider(height: 1, color: Color(0xFFEAECF0)),
            const SizedBox(height: 13),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                faq.answer,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.75,
                  color: Color(0xFF475467),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                const Text(
                  'Was this helpful?',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _textSecondary,
                  ),
                ),
                const Spacer(),
                _FeedbackButton(
                  icon: Icons.thumb_up_rounded,
                  label: 'Yes',
                  selected: feedback == true,
                  onPressed: () => _recordFeedback(faq, true),
                ),
                const SizedBox(width: 8),
                _FeedbackButton(
                  icon: Icons.thumb_down_rounded,
                  label: 'No',
                  selected: feedback == false,
                  onPressed: () => _recordFeedback(faq, false),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEAECF0)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const _IconSurface(
            icon: Icons.search_off_rounded,
            background: Color(0xFFEEF4FF),
            foreground: _primary,
            size: 56,
          ),
          const SizedBox(height: 16),
          const Text(
            'No matching answers found',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Try checking your spelling or selecting a different category.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, height: 1.5, color: _textSecondary),
          ),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: _clearFilters,
            style: OutlinedButton.styleFrom(
              foregroundColor: _primary,
              side: const BorderSide(color: Color(0xFFD0D5DD)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Reset search'),
          ),
        ],
      ),
    );
  }

  Widget _buildContactCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: _navy,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'Still need help?',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Our support team is ready to assist you with your trips and bookings.',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: Colors.white.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _showContactOptions,
              style: FilledButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(51),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.support_agent_rounded, size: 18),
              label: const Text('Contact support'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _showIssueGuidance,
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: const Text('Report an app problem'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(49),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 17),
          const _InformationNotice(
            icon: Icons.shield_outlined,
            text:
                'Support should never ask you to disclose your password, '
                'PIN, or OTP.',
          ),
        ],
      ),
    );
  }

  IconData _iconForCategory(String category) {
    return switch (category) {
      'Bookings' => Icons.event_available_rounded,
      'Payments' => Icons.account_balance_wallet_outlined,
      'Tickets' => Icons.confirmation_number_outlined,
      'Account' => Icons.person_outline_rounded,
      'App issues' => Icons.build_outlined,
      _ => Icons.help_outline_rounded,
    };
  }
}

class _SupportFaq {
  const _SupportFaq({
    required this.id,
    required this.category,
    required this.question,
    required this.answer,
    this.keywords = const <String>[],
  });

  final int id;
  final String category;
  final String question;
  final String answer;
  final List<String> keywords;
}

class _IconSurface extends StatelessWidget {
  const _IconSurface({
    required this.icon,
    required this.background,
    required this.foreground,
    this.size = 44,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(size * 0.30),
      ),
      child: Icon(icon, size: size * 0.48, color: foreground),
    );
  }
}

class _InformationNotice extends StatelessWidget {
  const _InformationNotice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F6FF),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFD8E6FF)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 19, color: const Color(0xFF175CD3)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 11,
                height: 1.6,
                color: Color(0xFF344054),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackButton extends StatelessWidget {
  const _FeedbackButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 15),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        foregroundColor: selected
            ? const Color(0xFF155EEF)
            : const Color(0xFF475467),
        backgroundColor: selected ? const Color(0xFFEAF1FF) : Colors.white,
        side: BorderSide(
          color: selected ? const Color(0xFF155EEF) : const Color(0xFFD0D5DD),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _DecorativeCircle extends StatelessWidget {
  const _DecorativeCircle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 22),
      ),
    );
  }
}
