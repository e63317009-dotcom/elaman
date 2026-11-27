library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_services.dart';
import '../l10n/app_localizations.dart';
import '../main.dart' show AppLanguageController;

@immutable
class AuditLogEntry {
  const AuditLogEntry({
    required this.id,
    required this.action,
    required this.entityType,
    required this.createdAt,
    this.actorUserId,
    this.actorLabel,
    this.entityId,
    this.ipAddress,
    this.details = const <String, dynamic>{},
  });

  final String id;
  final String action;
  final String entityType;
  final DateTime createdAt;
  final String? actorUserId;
  final String? actorLabel;
  final String? entityId;
  final String? ipAddress;
  final Map<String, dynamic> details;

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> parsedDetails = _parseDetails(
      json['details'] ??
          json['metadata'] ??
          json['payload'] ??
          json['changes'] ??
          json['data'],
    );

    final String rawId =
        _cleanNullableString(
          json['id'] ?? json['log_id'] ?? json['uuid'] ?? json['_id'],
        ) ??
        '0';

    final DateTime parsedDate = _parseTimestamp(
      json['created_at'] ??
          json['timestamp'] ??
          json['createdAt'] ??
          json['time'] ??
          parsedDetails['timestamp'],
    );

    final String? actorUuid = _cleanNullableString(
      json['actor_user_id'] ??
          json['actorUserId'] ??
          json['user_id'] ??
          json['userId'] ??
          parsedDetails['user_id'],
    );

    final String? actorName = _cleanNullableString(
      json['actor_label'] ??
          json['actorLabel'] ??
          json['actor_name'] ??
          json['actor'] ??
          json['user_email'] ??
          json['email'] ??
          json['username'] ??
          parsedDetails['actor_name'] ??
          parsedDetails['actor'] ??
          parsedDetails['email'],
    );

    final String? ip = _cleanNullableString(
      json['ip_address'] ??
          json['ipAddress'] ??
          json['ip'] ??
          json['client_ip'] ??
          parsedDetails['ip_address'] ??
          parsedDetails['ip'],
    );

    final String rawAction =
        _cleanNullableString(
          json['action'] ??
              json['event'] ??
              json['event_type'] ??
              json['eventType'] ??
              json['type'] ??
              json['activity'] ??
              json['title'],
        ) ??
        'ROUTINE_ACTIVITY';

    final String rawEntity =
        _cleanNullableString(
          json['entity_type'] ??
              json['entityType'] ??
              json['entity'] ??
              json['resource'] ??
              json['category'] ??
              json['module'],
        ) ??
        'activity';

    return AuditLogEntry(
      id: rawId,
      action: rawAction.toUpperCase(),
      entityType: rawEntity.toLowerCase(),
      createdAt: parsedDate,
      actorUserId: actorUuid,
      actorLabel: actorName,
      entityId: _cleanNullableString(
        json['entity_id'] ??
            json['entityId'] ??
            json['resource_id'] ??
            json['target_id'] ??
            parsedDetails['entity_id'],
      ),
      ipAddress: ip,
      details: parsedDetails.isEmpty && json.isNotEmpty
          ? Map<String, dynamic>.unmodifiable(json)
          : parsedDetails,
    );
  }

  static String? _cleanNullableString(Object? value) {
    if (value == null) return null;
    final String text = value.toString().trim();
    if (text.isEmpty || text.toLowerCase() == 'null') return null;
    return text;
  }

  static DateTime _parseTimestamp(Object? raw) {
    if (raw is DateTime) return raw;
    if (raw is String && raw.trim().isNotEmpty) {
      final DateTime? parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed;
    }
    if (raw is num) {
      final int millis = raw > 1e12 ? raw.toInt() : (raw * 1000).toInt();
      return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
    }
    return DateTime.now().toUtc();
  }

  static Map<String, dynamic> _parseDetails(Object? raw) {
    if (raw is Map<String, dynamic>) {
      return Map<String, dynamic>.unmodifiable(raw);
    }
    if (raw is Map) {
      return Map<String, dynamic>.unmodifiable(
        raw.map<String, dynamic>(
          (dynamic key, dynamic value) =>
              MapEntry<String, dynamic>(key.toString(), value),
        ),
      );
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw.trim());
        if (decoded is Map<String, dynamic>) {
          return Map<String, dynamic>.unmodifiable(decoded);
        }
        if (decoded is Map) {
          return Map<String, dynamic>.unmodifiable(
            decoded.map<String, dynamic>(
              (dynamic key, dynamic value) =>
                  MapEntry<String, dynamic>(key.toString(), value),
            ),
          );
        }
        return Map<String, dynamic>.unmodifiable(<String, dynamic>{
          'summary': raw.trim(),
        });
      } catch (_) {
        return Map<String, dynamic>.unmodifiable(<String, dynamic>{
          'summary': raw.trim(),
        });
      }
    }
    return const <String, dynamic>{};
  }

  bool get isHighRisk {
    final String combined =
        '$action $entityType ${details['status'] ?? ''} ${details['severity'] ?? ''} ${details['error'] ?? ''}'
            .toLowerCase();
    return combined.contains('fail') ||
        combined.contains('error') ||
        combined.contains('reject') ||
        combined.contains('cancel') ||
        combined.contains('deny') ||
        combined.contains('warn') ||
        combined.contains('conflict') ||
        combined.contains('lock_conflict') ||
        combined.contains('unauthorized') ||
        combined.contains('forbidden');
  }

  String get detailsSummary {
    if (details.isEmpty) return '';
    final List<String> parts = <String>[];
    details.forEach((String key, Object? value) {
      if (value == null) return;
      final String valStr = value is Map || value is List
          ? jsonEncode(value)
          : value.toString().trim();
      if (valStr.isNotEmpty) {
        parts.add('$key: $valStr');
      }
    });
    return parts.join(' · ');
  }

  String get formattedDetailsJson {
    if (details.isEmpty) return '{}';
    const JsonEncoder encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(details);
  }
}

typedef AuditLogLoader = Future<List<AuditLogEntry>> Function();

class AuditLogsScreen extends StatefulWidget {
  const AuditLogsScreen({
    super.key,
    this.logLoader,
    this.initialEntityFilter,
    this.onLogout,
  });

  final AuditLogLoader? logLoader;
  final String? initialEntityFilter;
  final Future<void> Function()? onLogout;

  @override
  State<AuditLogsScreen> createState() => _AuditLogsScreenState();
}

class _AuditLogsScreenState extends State<AuditLogsScreen> {
  static const Color _primary = Color(0xFF126B45);
  static const Color _primarySoft = Color(0xFFE8F4EE);
  static const Color _danger = Color(0xFFB42318);
  static const Color _dangerSoft = Color(0xFFFEF3F2);
  static const Color _infoSoft = Color(0xFFEFF4FF);
  static const Color _infoText = Color(0xFF1D4ED8);
  static const Color _background = Color(0xFFF5F7FA);
  static const Color _surface = Color(0xFFFFFFFF);
  static const Color _textPrimary = Color(0xFF172B3A);
  static const Color _textSecondary = Color(0xFF667085);
  static const Color _border = Color(0xFFE3EAEE);

  final TextEditingController _searchController = TextEditingController();

  List<AuditLogEntry> _logs = const <AuditLogEntry>[];
  bool _isLoading = false;
  bool _hasError = false;
  bool _hasServiceLoader = false;
  bool _highRiskOnly = false;
  bool _isLoggingOut = false;
  String _searchQuery = '';
  late String _selectedEntity;
  int _requestId = 0;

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
    final String? initial = widget.initialEntityFilter?.trim().toLowerCase();
    _selectedEntity = (initial == null || initial.isEmpty) ? 'all' : initial;
    _loadLogs();
  }

  @override
  void dispose() {
    _requestId++;
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _clearSessionIfPossible() async {
    try {
      final dynamic svc = AppServices.instance;
      for (final String methodName in <String>[
        'logout',
        'signOut',
        'clearSession',
        'clearAuth',
      ]) {
        try {
          final Object? res = switch (methodName) {
            'logout' => svc.logout(),
            'signOut' => svc.signOut(),
            'clearSession' => svc.clearSession(),
            'clearAuth' => svc.clearAuth(),
            _ => null,
          };
          if (res is Future) {
            await res;
          }
          return;
        } catch (_) {}
      }
      try {
        svc.authToken = null;
      } catch (_) {}
      try {
        svc.token = null;
      } catch (_) {}
    } catch (_) {}
  }

  Future<void> _handleLogout() async {
    if (_isLoggingOut) return;
    setState(() {
      _isLoggingOut = true;
    });

    try {
      if (widget.onLogout != null) {
        await widget.onLogout!.call();
      } else {
        await _clearSessionIfPossible();
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _isLoggingOut = false;
    });

    final NavigatorState navigator = Navigator.of(context);
    navigator.popUntil((Route<dynamic> route) => route.isFirst);

    if (mounted) {
      final bool canPop = navigator.canPop();
      if (!canPop) {
        try {
          await navigator.pushNamedAndRemoveUntil(
            '/login',
            (Route<dynamic> route) => false,
          );
        } catch (_) {}
      }
    }
  }

  Future<void> _selectLanguage(String code) async {
    try {
      await AppLanguageController.setLanguageCode(code);
    } catch (_) {
      try {
        await AppLanguageController.setLocale(Locale(code));
      } catch (_) {}
    }
    if (mounted) {
      setState(() {});
    }
  }

  Widget _buildAppBarLanguageAction(AppLocalizations? l10n) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.translate_rounded, color: _primary),
      tooltip: _tr(l10n, en: 'Language', am: 'ቋንቋ', om: 'Afaan', ti: 'ቋንቋ'),
      onSelected: (String code) => _selectLanguage(code),
      itemBuilder: (BuildContext menuContext) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'en', child: Text('English')),
        PopupMenuItem<String>(value: 'am', child: Text('አማርኛ')),
        PopupMenuItem<String>(value: 'om', child: Text('Afaan Oromoo')),
        PopupMenuItem<String>(value: 'ti', child: Text('ትግርኛ')),
      ],
    );
  }

  AuditLogLoader? _resolveEffectiveLoader() {
    if (widget.logLoader != null) return widget.logLoader;
    try {
      final dynamic svc = AppServices.instance;
      final Object? directLoader = svc.auditLogLoader;
      if (directLoader is AuditLogLoader) {
        return directLoader;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _loadLogs() async {
    final AuditLogLoader? loader = _resolveEffectiveLoader();
    if (loader == null) {
      if (!mounted) return;
      setState(() {
        _hasServiceLoader = false;
        _logs = const <AuditLogEntry>[];
        _isLoading = false;
        _hasError = false;
      });
      return;
    }

    final int reqId = ++_requestId;
    setState(() {
      _hasServiceLoader = true;
      _isLoading = true;
      _hasError = false;
    });

    try {
      final List<AuditLogEntry> items = await loader();
      if (!mounted || reqId != _requestId) return;
      final List<AuditLogEntry> sorted = List<AuditLogEntry>.of(items)
        ..sort(
          (AuditLogEntry a, AuditLogEntry b) =>
              b.createdAt.compareTo(a.createdAt),
        );
      setState(() {
        _logs = List<AuditLogEntry>.unmodifiable(sorted);
        _isLoading = false;
        _hasError = false;
      });
    } catch (_) {
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  List<String> _buildEntityFilters() {
    final Set<String> entities = <String>{'all'};
    for (final AuditLogEntry item in _logs) {
      final String clean = item.entityType.trim().toLowerCase();
      if (clean.isNotEmpty) {
        entities.add(clean);
      }
    }
    entities.addAll(const <String>[
      'auth',
      'booking',
      'payment',
      'ticket',
      'trip',
    ]);
    return List<String>.unmodifiable(entities);
  }

  String _entityLabel(AppLocalizations? l10n, String entity) {
    return switch (entity.toLowerCase()) {
      'all' => _tr(l10n, en: 'All', am: 'ሁሉም', om: 'Hunda', ti: 'ኩሉ'),
      'auth' => _tr(l10n, en: 'Auth', am: 'መግቢያ', om: 'Seensa', ti: 'መእተዊ'),
      'booking' => _tr(
        l10n,
        en: 'Bookings',
        am: 'ቦታ ማስያዝ',
        om: 'Qabiinsa',
        ti: 'ምሓዝ ቦታ',
      ),
      'payment' => _tr(
        l10n,
        en: 'Payments',
        am: 'ክፍያዎች',
        om: 'Kaffaltii',
        ti: 'ክፍሊታት',
      ),
      'ticket' => _tr(
        l10n,
        en: 'Tickets',
        am: 'ትኬቶች',
        om: 'Tikeetii',
        ti: 'ቲኬታት',
      ),
      'trip' => _tr(l10n, en: 'Trips', am: 'ጉዞዎች', om: 'Imala', ti: 'ጉዕዞታት'),
      _ => entity.toUpperCase(),
    };
  }

  bool _matchesEntity(AuditLogEntry entry) {
    if (_selectedEntity == 'all') return true;
    final String e = entry.entityType.trim().toLowerCase();
    final String a = entry.action.trim().toLowerCase();
    if (e == _selectedEntity) return true;
    return switch (_selectedEntity) {
      'auth' =>
        e.contains('auth') ||
            e.contains('user') ||
            a.contains('login') ||
            a.contains('logout'),
      'booking' =>
        e.contains('book') ||
            e.contains('seat') ||
            a.contains('book') ||
            a.contains('seat'),
      'payment' =>
        e.contains('pay') ||
            a.contains('pay') ||
            a.contains('telebirr') ||
            a.contains('cbe'),
      'ticket' => e.contains('ticket') || a.contains('ticket'),
      'trip' =>
        e.contains('trip') ||
            e.contains('route') ||
            a.contains('trip') ||
            a.contains('search'),
      _ => e.contains(_selectedEntity) || a.contains(_selectedEntity),
    };
  }

  List<AuditLogEntry> _buildFilteredLogs() {
    final String q = _searchQuery.trim().toLowerCase();
    final List<AuditLogEntry> result = <AuditLogEntry>[];
    for (final AuditLogEntry entry in _logs) {
      if (_highRiskOnly && !entry.isHighRisk) {
        continue;
      }
      if (!_matchesEntity(entry)) {
        continue;
      }
      if (q.isEmpty) {
        result.add(entry);
        continue;
      }
      final String hay = <String>[
        entry.id,
        entry.action,
        entry.entityType,
        entry.entityId ?? '',
        entry.actorUserId ?? '',
        entry.actorLabel ?? '',
        entry.ipAddress ?? '',
        entry.detailsSummary,
      ].join(' ').toLowerCase();
      if (hay.contains(q)) {
        result.add(entry);
      }
    }
    return List<AuditLogEntry>.unmodifiable(result);
  }

  String _formatTimestamp(DateTime dt) {
    final DateTime local = dt.toLocal();
    final String year = local.year.toString().padLeft(4, '0');
    final String month = local.month.toString().padLeft(2, '0');
    final String day = local.day.toString().padLeft(2, '0');
    final String hour = local.hour.toString().padLeft(2, '0');
    final String minute = local.minute.toString().padLeft(2, '0');
    final String second = local.second.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute:$second';
  }

  String _buildPlainSummary(AuditLogEntry entry) {
    final StringBuffer buf = StringBuffer()
      ..writeln('#${entry.id} | ${entry.action}')
      ..writeln(
        'Entity: ${entry.entityType}${entry.entityId != null ? ' (${entry.entityId})' : ''}',
      )
      ..writeln('Time: ${_formatTimestamp(entry.createdAt)}');
    if (entry.actorLabel != null) {
      buf.writeln('Actor: ${entry.actorLabel}');
    }
    if (entry.actorUserId != null) {
      buf.writeln('Actor ID: ${entry.actorUserId}');
    }
    if (entry.ipAddress != null) {
      buf.writeln('IP: ${entry.ipAddress}');
    }
    if (entry.details.isNotEmpty) {
      buf.writeln('Details: ${entry.formattedDetailsJson}');
    }
    return buf.toString().trim();
  }

  Future<void> _copyText(
    String text,
    AppLocalizations? l10n, {
    String? amMsg,
    String? enMsg,
  }) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            _tr(
              l10n,
              en: enMsg ?? 'Copied to clipboard.',
              am: amMsg ?? 'ወደ clipboard ተቀድቷል።',
              om: ' gara clipboard garagalffameera.',
              ti: 'ናብ clipboard ተቐዲሑ።',
            ),
          ),
        ),
      );
  }

  Future<void> _copyEntry(AuditLogEntry entry, AppLocalizations? l10n) async {
    await _copyText(
      _buildPlainSummary(entry),
      l10n,
      amMsg: 'የኦዲት መዝገብ #${entry.id} ተቀድቷል።',
      enMsg: 'Audit log #${entry.id} copied.',
    );
  }

  Future<void> _openEntryDetails(
    AuditLogEntry entry,
    AppLocalizations? l10n,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (BuildContext sheetContext) {
        final List<Widget> metaRows = <Widget>[
          _MetaRow(
            label: _tr(
              l10n,
              en: 'Log ID',
              am: 'የመዝገብ መለያ',
              om: 'Eenyummaa Galmee',
              ti: 'መለለዪ መዝገብ',
            ),
            value: '#${entry.id}',
          ),
          _MetaRow(
            label: _tr(l10n, en: 'Timestamp', am: 'ጊዜ', om: 'Yeroo', ti: 'ግዜ'),
            value: _formatTimestamp(entry.createdAt),
          ),
          _MetaRow(
            label: _tr(l10n, en: 'Entity', am: 'አካል', om: 'Qaama', ti: 'ኣካል'),
            value: entry.entityId != null
                ? '${entry.entityType} (${entry.entityId})'
                : entry.entityType,
          ),
        ];

        if (entry.actorLabel != null) {
          metaRows.add(
            _MetaRow(
              label: _tr(
                l10n,
                en: 'Actor',
                am: 'ፈጻሚ',
                om: 'Raawwachiisaa',
                ti: 'ፈጻሚ',
              ),
              value: entry.actorLabel!,
            ),
          );
        }
        if (entry.actorUserId != null) {
          metaRows.add(
            _MetaRow(
              label: _tr(
                l10n,
                en: 'Actor UUID',
                am: 'የተጠቃሚ UUID',
                om: 'UUID Fayyadamaa',
                ti: 'UUID ተጠቃሚ',
              ),
              value: entry.actorUserId!,
            ),
          );
        }
        if (entry.ipAddress != null) {
          metaRows.add(
            _MetaRow(
              label: _tr(
                l10n,
                en: 'IP Address',
                am: 'አይፒ አድራሻ',
                om: 'Teessoo IP',
                ti: 'ኣድራሻ IP',
              ),
              value: entry.ipAddress!,
            ),
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: _border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        entry.action,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: entry.isHighRisk ? _danger : _textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: _tr(
                        l10n,
                        en: 'Copy Summary',
                        am: 'ማጠቃለያ ቅዳ',
                        om: 'Cuunfaa Garagalchi',
                        ti: 'ጽማቕ ቅዳሕ',
                      ),
                      onPressed: () => _copyEntry(entry, l10n),
                      icon: const Icon(
                        Icons.content_copy_rounded,
                        color: _primary,
                      ),
                    ),
                    IconButton(
                      tooltip: _tr(
                        l10n,
                        en: 'Copy JSONB',
                        am: 'JSONB ቅዳ',
                        om: 'JSONB Garagalchi',
                        ti: 'JSONB ቅዳሕ',
                      ),
                      onPressed: () => _copyText(
                        entry.formattedDetailsJson,
                        l10n,
                        amMsg: 'JSONB መረጃ ተቀድቷል።',
                        enMsg: 'JSONB payload copied.',
                      ),
                      icon: const Icon(
                        Icons.data_object_rounded,
                        color: _primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...metaRows,
                const SizedBox(height: 12),
                Text(
                  _tr(
                    l10n,
                    en: 'Details (JSONB)',
                    am: 'ዝርዝር መረጃ',
                    om: "Bal'ina Odeeffannoo",
                    ti: 'ዝርዝር ሓበሬታ',
                  ),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _border),
                  ),
                  child: SelectableText(
                    entry.formattedDetailsJson,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: _textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final List<String> entityFilters = _buildEntityFilters();
    final List<AuditLogEntry> visibleLogs = _buildFilteredLogs();
    final int highRiskCount = _logs
        .where((AuditLogEntry item) => item.isHighRisk)
        .length;

    final List<Widget> filterChildren = <Widget>[
      FilterChip(
        selected: _highRiskOnly,
        showCheckmark: true,
        selectedColor: _dangerSoft,
        checkmarkColor: _danger,
        side: BorderSide(color: _highRiskOnly ? _danger : _border),
        label: Text(
          _tr(
            l10n,
            en: 'Alerts & Errors',
            am: 'ማንቂያ እና ስህተት',
            om: 'Akeekkachiisaafi Dogoggora',
            ti: 'መጠንቀቕታን ጌጋን',
          ),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: _highRiskOnly ? _danger : _textPrimary,
          ),
        ),
        onSelected: (bool selected) {
          setState(() {
            _highRiskOnly = selected;
          });
        },
      ),
      const SizedBox(width: 8),
    ];

    for (final String entity in entityFilters) {
      final bool isSelected = _selectedEntity == entity;
      filterChildren.add(
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            selected: isSelected,
            showCheckmark: false,
            selectedColor: _primarySoft,
            side: BorderSide(color: isSelected ? _primary : _border),
            label: Text(
              _entityLabel(l10n, entity),
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected ? _primary : _textPrimary,
              ),
            ),
            onSelected: (_) {
              setState(() {
                _selectedEntity = entity;
              });
            },
          ),
        ),
      );
    }

    final List<Widget> listChildren = <Widget>[
      Row(
        children: <Widget>[
          Expanded(
            child: _StatCard(
              label: _tr(
                l10n,
                en: 'Total Logs',
                am: 'ጠቅላላ መዝገብ',
                om: 'Galmee Hundaa',
                ti: 'ጠቕላላ መዝገብ',
              ),
              value: '${_logs.length}',
              valueColor: _primary,
              bgColor: _surface,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _StatCard(
              label: _tr(
                l10n,
                en: 'Alerts',
                am: 'ማንቂያዎች',
                om: 'Akeekkachiisa',
                ti: 'መጠንቀቕታታት',
              ),
              value: '$highRiskCount',
              valueColor: highRiskCount > 0 ? _danger : _textPrimary,
              bgColor: highRiskCount > 0 ? _dangerSoft : _surface,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _StatCard(
              label: _tr(
                l10n,
                en: 'Visible',
                am: 'የሚታዩ',
                om: 'Mul’atan',
                ti: 'ዝርኣዩ',
              ),
              value: '${visibleLogs.length}',
              valueColor: _infoText,
              bgColor: _infoSoft,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _searchController,
        onChanged: (String value) {
          setState(() {
            _searchQuery = value;
          });
        },
        decoration: InputDecoration(
          hintText: _tr(
            l10n,
            en: 'Search action, entity ID, actor, or IP...',
            am: 'ድርጊት፣ መለያ፣ ፈጻሚ ወይም IP ይፈልጉ...',
            om: 'Gocha, ID qaamaa, raawwachiisaa ykn IP barbaadi...',
            ti: 'ተግባር፡ መለለዪ ኣካል፡ ፈጻሚ ወይ IP ድለ...',
          ),
          prefixIcon: const Icon(Icons.search_rounded, color: _textSecondary),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: _tr(
                    l10n,
                    en: 'Clear',
                    am: 'አጽዳ',
                    om: 'Haqi',
                    ti: 'ኣጽሪ',
                  ),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                    });
                  },
                  icon: const Icon(Icons.close_rounded, color: _textSecondary),
                ),
          filled: true,
          fillColor: _surface,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _primary, width: 1.5),
          ),
        ),
      ),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: filterChildren),
      ),
      const SizedBox(height: 14),
    ];

    listChildren.addAll(_buildBodyItems(l10n, visibleLogs));

    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _surface,
        foregroundColor: _textPrimary,
        elevation: 0,
        scrolledUnderElevation: 1,
        title: Text(
          _tr(
            l10n,
            en: 'Audit Logs',
            am: 'የኦዲት መዝገቦች',
            om: 'Galmee Odiitii',
            ti: 'መዝገባት ኦዲት',
          ),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: _tr(
              l10n,
              en: 'Refresh',
              am: 'ያድሱ',
              om: 'Haaromsaa',
              ti: 'ኣሐድስ',
            ),
            onPressed: _isLoading ? null : _loadLogs,
            icon: const Icon(Icons.refresh_rounded, color: _primary),
          ),
          _buildAppBarLanguageAction(l10n),
          IconButton(
            tooltip: _tr(l10n, en: 'Logout', am: 'ውጣ', om: "Ba'i", ti: 'ውጻእ'),
            onPressed: _isLoggingOut ? null : _handleLogout,
            icon: _isLoggingOut
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _danger,
                    ),
                  )
                : const Icon(Icons.logout_rounded, color: _danger),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadLogs,
        color: _primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: listChildren,
        ),
      ),
    );
  }

  List<Widget> _buildBodyItems(
    AppLocalizations? l10n,
    List<AuditLogEntry> visibleLogs,
  ) {
    if (_isLoading) {
      return const <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(vertical: 56),
          child: Center(child: CircularProgressIndicator(color: _primary)),
        ),
      ];
    }

    if (_hasError) {
      return <Widget>[
        _EmptyStateCard(
          icon: Icons.cloud_off_rounded,
          title: _tr(
            l10n,
            en: 'Failed to load audit logs',
            am: 'የኦዲት መዝገቦችን መጫን አልተቻለም',
            om: "Galmee odiitii fe'uun hin danda'amne",
            ti: 'መዝገባት ኦዲት ምጽዓን ኣይተኻእለን',
          ),
          subtitle: _tr(
            l10n,
            en: 'Verify backend connectivity and try again.',
            am: 'የ backend ግንኙነትን አረጋግጠው እንደገና ይሞክሩ።',
            om: "Walqunnamtii backend mirkaneessaa irra deebi'ii yaalaa.",
            ti: 'ርክብ backend ኣረጋጊጽኩም ደጊምኩም ፈትኑ።',
          ),
          actionLabel: _tr(
            l10n,
            en: 'Retry',
            am: 'እንደገና ይሞክሩ',
            om: "Irra deebi'ii yaalaa",
            ti: 'ደጊምኩም ፈትኑ',
          ),
          onAction: _loadLogs,
        ),
      ];
    }

    if (!_hasServiceLoader) {
      return <Widget>[
        _EmptyStateCard(
          icon: Icons.verified_user_outlined,
          title: _tr(
            l10n,
            en: 'Audit loader not wired yet',
            am: 'የኦዲት መጫኛ እስካሁን አልተገናኘም',
            om: "Fe'aan odiitii ammaaf hin walqabsiifamne",
            ti: 'መጽዓን ኦዲት ክሳብ ሕጂ ኣይተኣሳሰረን',
          ),
          subtitle: _tr(
            l10n,
            en: 'Connect AuditLogsScreen to your FastAPI audit endpoint via logLoader or AppServices.',
            am: 'AuditLogsScreenን ከ FastAPI የኦዲት endpoint ጋር በ logLoader ወይም በ AppServices ያገናኙ።',
            om: 'AuditLogsScreen endpoint odiitii FastAPI wajjin logLoader ykn AppServices fayyadamuun walqabsiisaa.',
            ti: 'AuditLogsScreen ምስ FastAPI endpoint ኦዲት ብ logLoader ወይ ብ AppServices ኣራኽቡ።',
          ),
          actionLabel: _tr(
            l10n,
            en: 'Refresh',
            am: 'ያድሱ',
            om: 'Haaromsaa',
            ti: 'ኣሐድስ',
          ),
          onAction: _loadLogs,
        ),
      ];
    }

    if (visibleLogs.isEmpty) {
      return <Widget>[
        _EmptyStateCard(
          icon: Icons.fact_check_outlined,
          title: _tr(
            l10n,
            en: 'No matching audit logs',
            am: 'የሚዛመድ የኦዲት መዝገብ አልተገኘም',
            om: 'Galmeen odiitii walsimu hin argamne',
            ti: 'ዝሰማማዕ መዝገብ ኦዲት ኣይተረኽበን',
          ),
          subtitle: _tr(
            l10n,
            en: 'Routine day-to-day activities, seat locks, bookings, and payments appear here.',
            am: 'የዕለት ተዕለት እንቅስቃሴዎች፣ የወንበር መያዝ፣ የቦታ ማስያዝ እና የክፍያ ክስተቶች እዚህ ይታያሉ።',
            om: "Sochii guyyaa guyyaa, cufamuu teessoo, qabiinsaafi kaffaltii asitti mul'atu.",
            ti: 'መዓልታዊ ንጥፈታት፡ ምዕጻው መንበር፡ ምሓዝ ቦታን ክፍሊታትን ኣብዚ ይርኣዩ።',
          ),
          actionLabel: _tr(
            l10n,
            en: 'Show All Logs',
            am: 'ሁሉንም መዝገቦች አሳይ',
            om: 'Galmee Hunda Agarsiisi',
            ti: 'ኩሉ መዝገባት ኣርኢ',
          ),
          onAction: () {
            _searchController.clear();
            setState(() {
              _searchQuery = '';
              _highRiskOnly = false;
              _selectedEntity = 'all';
            });
            _loadLogs();
          },
        ),
      ];
    }

    final List<Widget> cards = <Widget>[];
    for (final AuditLogEntry entry in visibleLogs) {
      final Color accentColor = entry.isHighRisk ? _danger : _primary;
      final Color badgeBg = entry.isHighRisk ? _dangerSoft : _primarySoft;

      final List<Widget> cardDetails = <Widget>[
        Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                entry.action,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _formatTimestamp(entry.createdAt),
                textAlign: TextAlign.end,
                style: const TextStyle(fontSize: 11, color: _textSecondary),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: _tr(
                l10n,
                en: 'Copy',
                am: 'ቅዳ',
                om: 'Garagalchi',
                ti: 'ቅዳሕ',
              ),
              onPressed: () => _copyEntry(entry, l10n),
              icon: const Icon(
                Icons.copy_rounded,
                size: 16,
                color: _textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '${entry.entityType}${entry.entityId != null ? ' · ${entry.entityId}' : ''}',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: _textPrimary,
          ),
        ),
      ];

      if (entry.actorLabel != null || entry.actorUserId != null) {
        cardDetails.add(const SizedBox(height: 4));
        cardDetails.add(
          Text(
            '${_tr(l10n, en: 'Actor', am: 'ፈጻሚ', om: 'Raawwachiisaa', ti: 'ፈጻሚ')}: ${entry.actorLabel ?? entry.actorUserId}',
            style: const TextStyle(fontSize: 12, color: _textSecondary),
          ),
        );
      }

      if (entry.ipAddress != null) {
        cardDetails.add(const SizedBox(height: 2));
        cardDetails.add(
          Text(
            '${_tr(l10n, en: 'IP', am: 'IP', om: 'IP', ti: 'IP')}: ${entry.ipAddress}',
            style: const TextStyle(fontSize: 11.5, color: _textSecondary),
          ),
        );
      }

      if (entry.detailsSummary.isNotEmpty) {
        cardDetails.add(const SizedBox(height: 6));
        cardDetails.add(
          Text(
            entry.detailsSummary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: _textPrimary),
          ),
        );
      }

      cards.add(
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: entry.isHighRisk
                  ? _danger.withValues(alpha: 0.35)
                  : _border,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openEntryDetails(entry, l10n),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: cardDetails,
              ),
            ),
          ),
        ),
      );
    }

    return List<Widget>.unmodifiable(cards);
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.bgColor,
  });

  final String label;
  final String value;
  final Color valueColor;
  final Color bgColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3EAEE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF667085),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF667085),
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF172B3A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyStateCard extends StatelessWidget {
  const _EmptyStateCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE3EAEE)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: const Color(0xFFE8F4EE),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: const Color(0xFF126B45), size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Color(0xFF172B3A),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              height: 1.4,
              color: Color(0xFF667085),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF126B45),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(
              actionLabel,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
