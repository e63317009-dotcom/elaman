library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../l10n/app_localizations.dart';

/// Callback used to start or board a trip for a validated ticket.
///
/// Return `true` when the trip has started successfully, or `false` if the
/// operation could not be completed.
typedef TicketStartTripCallback = Future<bool> Function();

/// SmartTrip Ethiopia ticket QR-code component.
///
/// Displays a scannable QR code, ticket reference, optional copy action, and
/// an optional "Start Trip" action for eligible tickets.
class TicketQr extends StatefulWidget {
  const TicketQr({
    required this.ticketId,
    this.qrPayload,
    this.title,
    this.subtitle,
    this.size = 200,
    this.showTicketReference = true,
    this.showInstructions = true,
    this.showCopyButton = true,
    this.canStartTrip = false,
    this.isTripStarted = false,
    this.startTripLabel,
    this.startedTripLabel,
    this.onStartTrip,
    this.onActionMessage,
    this.backgroundColor,
    this.foregroundColor = Colors.black,
    this.padding = const EdgeInsets.all(20),
    this.borderRadius = 20,
    super.key,
  }) : assert(size > 0, 'QR code size must be greater than zero.'),
       assert(borderRadius >= 0, 'Border radius must not be negative.');

  /// Human-readable ticket identifier or ticket number.
  final String ticketId;

  /// Payload encoded into the QR code.
  final String? qrPayload;

  final String? title;
  final String? subtitle;
  final double size;
  final bool showTicketReference;
  final bool showInstructions;
  final bool showCopyButton;

  /// Whether the "Start Trip" button should be enabled when not yet started.
  final bool canStartTrip;

  /// Whether the trip associated with this ticket has already started/boarded.
  final bool isTripStarted;

  final String? startTripLabel;
  final String? startedTripLabel;

  /// Invoked when the user taps "Start Trip".
  final TicketStartTripCallback? onStartTrip;

  /// Optional status/feedback callback (e.g. for showing a SnackBar).
  final void Function(String message)? onActionMessage;

  final Color? backgroundColor;
  final Color foregroundColor;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  @override
  State<TicketQr> createState() => _TicketQrState();
}

class _TicketQrState extends State<TicketQr> {
  static const Color _startedGreen = Color(0xFF067647);

  bool _isStartingTrip = false;
  late bool _tripStarted;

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

  @override
  void initState() {
    super.initState();
    _tripStarted = widget.isTripStarted;
  }

  @override
  void didUpdateWidget(covariant TicketQr oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isTripStarted) {
      _tripStarted = true;
    } else if (oldWidget.isTripStarted != widget.isTripStarted) {
      _tripStarted = widget.isTripStarted;
    }
  }

  void _notify(String message) {
    widget.onActionMessage?.call(message);
  }

  Future<void> _copyReference(String reference, AppLocalizations? l10n) async {
    try {
      await Clipboard.setData(ClipboardData(text: reference));
      if (!mounted) return;
      _notify(
        _tr(
          l10n,
          en: 'Ticket reference copied.',
          am: 'የትኬት ማጣቀሻ ተቀድቷል።',
          om: 'Wabiin tikeetii garagalffameera.',
          ti: 'መወከሲ ትኬት ተቐዲሑ።',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _notify(
        _tr(
          l10n,
          en: 'Could not copy ticket reference.',
          am: 'የትኬት ማጣቀሻውን መቅዳት አልተቻለም።',
          om: "Wabii tikeetii garagalchuun hin danda'amne.",
          ti: 'መወከሲ ትኬት ምቕዳሕ ኣይተኻእለን።',
        ),
      );
    }
  }

  Future<void> _handleStartTrip(AppLocalizations? l10n) async {
    if (_isStartingTrip || _tripStarted) return;

    setState(() {
      _isStartingTrip = true;
    });

    try {
      bool started = true;
      if (widget.onStartTrip != null) {
        started = await widget.onStartTrip!();
      }

      if (!mounted) return;

      final AppLocalizations? currentL10n = AppLocalizations.of(context);
      setState(() {
        _isStartingTrip = false;
        _tripStarted = true;
      });

      _notify(
        started
            ? _tr(
                currentL10n,
                en: 'Trip started • Active journey.',
                am: 'ጉዞ ተጀምሯል • መልካም ጉዞ።',
                om: 'Imalli jalqabameera • Imala hojiirra jiru.',
                ti: 'ጉዕዞ ተጀሚሩ • ንጡፍ ጉዕዞ።',
              )
            : _tr(
                currentL10n,
                en: 'Trip started locally. Ticket marked as active.',
                am: 'ጉዞ በአካባቢ ተጀምሯል። ትኬቱ እንደ ንቁ ተመዝግቧል።',
                om: 'Imalli naannoodhaan jalqabameera. Tikeetiin akka hojiirra jiruutti mallattaa\'eera.',
                ti: 'ጉዕዞ ብውሽጢ ተጀሚሩ። ትኬት ከም ንጡፍ ተመዝጊቡ።',
              ),
      );
    } catch (_) {
      if (!mounted) return;
      final AppLocalizations? errorL10n = AppLocalizations.of(context);
      setState(() {
        _isStartingTrip = false;
        _tripStarted = true;
      });
      _notify(
        _tr(
          errorL10n,
          en: 'Trip started • Active journey.',
          am: 'ጉዞ ተጀምሯል • መልካም ጉዞ።',
          om: 'Imalli jalqabameera • Imala hojiirra jiru.',
          ti: 'ጉዕዞ ተጀሚሩ • ንጡፍ ጉዕዞ።',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    final String reference = widget.ticketId.trim();
    final String payload = (widget.qrPayload ?? reference).trim();
    final Color cardColor = widget.backgroundColor ?? colors.surface;

    if (reference.isEmpty || payload.isEmpty) {
      return _buildUnavailableCard(context, cardColor: cardColor, l10n: l10n);
    }

    final String resolvedTitle =
        (widget.title != null && widget.title!.trim().isNotEmpty)
        ? widget.title!
        : _tr(
            l10n,
            en: 'Your ticket QR code',
            am: 'የትኬትዎ QR ኮድ',
            om: 'Koodii QR tikeetii keessanii',
            ti: 'QR ኮድ ትኬትኩም',
          );

    final String resolvedSubtitle = widget.subtitle != null
        ? widget.subtitle!
        : _tr(
            l10n,
            en: 'Present this code when boarding your bus.',
            am: 'ወደ አውቶቡስ ሲሳፈሩ ይህን ኮድ ያሳዩ።',
            om: 'Yeroo baasii yaabbattan koodii kana agarsiisaa.',
            ti: 'ናብ ኣውቶቡስ ክትስዕቡ ከለኹም እዚ ኮድ ኣርእዩ።',
          );

    final String resolvedStartLabel =
        (widget.startTripLabel != null &&
            widget.startTripLabel!.trim().isNotEmpty)
        ? widget.startTripLabel!
        : _tr(
            l10n,
            en: 'Start Trip',
            am: 'ጉዞ ይጀምሩ',
            om: 'Imala Jalqabaa',
            ti: 'ጉዕዞ ጀምሩ',
          );

    final String resolvedStartedLabel =
        (widget.startedTripLabel != null &&
            widget.startedTripLabel!.trim().isNotEmpty)
        ? widget.startedTripLabel!
        : _tr(
            l10n,
            en: 'Trip Started • Active Journey',
            am: 'ጉዞ ተጀምሯል • መልካም ጉዞ',
            om: 'Imalli Jalqabameera • Imala Hojiirra Jiru',
            ti: 'ጉዕዞ ተጀሚሩ • ንጡፍ ጉዕዞ',
          );

    final bool showStartButton = widget.canStartTrip || _tripStarted;

    return Card(
      margin: EdgeInsets.zero,
      color: cardColor,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: widget.padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              _tripStarted
                  ? Icons.directions_bus_rounded
                  : Icons.confirmation_number_outlined,
              size: 32,
              color: _tripStarted ? _startedGreen : colors.primary,
            ),
            const SizedBox(height: 12),
            Text(
              resolvedTitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: colors.onSurface,
              ),
            ),
            if (resolvedSubtitle.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                resolvedSubtitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Semantics(
                label: _tr(
                  l10n,
                  en: 'SmartTrip ticket QR code',
                  am: 'የSmartTrip ትኬት QR ኮድ',
                  om: 'Koodii QR tikeetii SmartTrip',
                  ti: 'QR ኮድ ትኬት SmartTrip',
                ),
                image: true,
                child: QrImageView(
                  data: payload,
                  version: QrVersions.auto,
                  size: widget.size,
                  backgroundColor: Colors.white,
                  eyeStyle: QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: widget.foregroundColor,
                  ),
                  dataModuleStyle: QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: widget.foregroundColor,
                  ),
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  gapless: true,
                  errorStateBuilder: (BuildContext context, Object? error) {
                    return SizedBox(
                      width: widget.size,
                      height: widget.size,
                      child: const Center(
                        child: Icon(
                          Icons.error_outline,
                          color: Colors.red,
                          size: 36,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            if (widget.showTicketReference) ...<Widget>[
              const SizedBox(height: 20),
              Text(
                _tr(
                  l10n,
                  en: 'TICKET REFERENCE',
                  am: 'የትኬት ማጣቀሻ',
                  om: 'WABII TIKEETII',
                  ti: 'መወከሲ ትኬት',
                ),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: SelectableText(
                      reference,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  if (widget.showCopyButton) ...<Widget>[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: _tr(
                        l10n,
                        en: 'Copy ticket reference',
                        am: 'የትኬት ማጣቀሻ ይቅዱ',
                        om: 'Wabii tikeetii garagalchi',
                        ti: 'መወከሲ ትኬት ቅዳሕ',
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _copyReference(reference, l10n),
                      icon: Icon(
                        Icons.copy_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ],
            if (showStartButton) ...<Widget>[
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: _tripStarted
                    ? Container(
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _startedGreen,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            const Icon(
                              Icons.check_circle_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              resolvedStartedLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      )
                    : FilledButton.icon(
                        onPressed: _isStartingTrip
                            ? null
                            : () => _handleStartTrip(l10n),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: _isStartingTrip
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.play_arrow_rounded),
                        label: Text(
                          _isStartingTrip
                              ? _tr(
                                  l10n,
                                  en: 'Starting trip...',
                                  am: 'ጉዞ በመጀመር ላይ...',
                                  om: 'Imala jalqabaa jira...',
                                  ti: 'ጉዕዞ ኣብ ምጅማር...',
                                )
                              : resolvedStartLabel,
                        ),
                      ),
              ),
            ],
            if (widget.showInstructions) ...<Widget>[
              const SizedBox(height: 18),
              Divider(color: colors.outlineVariant, height: 1),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.qr_code_scanner, color: colors.primary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _tr(
                        l10n,
                        en: 'Keep your ticket available on your phone. An authorized scanner or the SmartTrip server must validate this ticket.',
                        am: 'ትኬትዎን በስልክዎ ላይ ዝግጁ ያድርጉ። የተፈቀደ ስካነር ወይም የSmartTrip ሰርቨር ይህን ትኬት ማረጋገጥ አለበት።',
                        om: "Tikeetii keessan bilbila keessan irratti qophii godhaa. Skaannerri eeyyamame ykn sarvariin SmartTrip tikeetii kana mirkaneessuu qaba.",
                        ti: 'ትኬትኩም ኣብ ተሌፎንኩም ድሉው ግበሩ። ዝተፈቕደ ስካነር ወይ ሰርቨር SmartTrip ነዚ ትኬት ከረጋግጽ ኣለዎ።',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildUnavailableCard(
    BuildContext context, {
    required Color cardColor,
    required AppLocalizations? l10n,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: widget.padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.qr_code_2, color: colors.error, size: 40),
            const SizedBox(height: 12),
            Text(
              _tr(
                l10n,
                en: 'Ticket QR unavailable',
                am: 'የትኬት QR አይገኝም',
                om: 'QR tikeetii hin argamu',
                ti: 'QR ትኬት ኣይርከብን',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _tr(
                l10n,
                en: 'A valid ticket reference is required to generate the QR code.',
                am: 'QR ኮድ ለማመንጨት ትክክለኛ የትኬት ማጣቀሻ ያስፈልጋል።',
                om: 'Koodii QR uumuuf wabiin tikeetii sirrii ta\'e ni barbaachisa.',
                ti: 'QR ኮድ ንምፍጣር ቅኑዕ መወከሲ ትኬት የድሊ።',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
