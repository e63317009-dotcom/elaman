/// SmartTrip Ethiopia — Production-oriented Home Screen.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_router.dart';
import '../core/app_services.dart';
import '../l10n/app_localizations.dart';
import '../main.dart' show LanguageSwitcherButton;
import '../models/trip.dart';
import 'trip_details_screen.dart';

class _QueuedTripItem {
  const _QueuedTripItem({
    required this.trip,
    required this.turnNumber,
    required this.totalInOriginQueue,
    required this.isNextInOrigin,
  });

  final Trip trip;
  final int turnNumber;
  final int totalInOriginQueue;
  final bool isNextInOrigin;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const int _pageSize = 50;
  static const Duration _searchDebounceDuration = Duration(milliseconds: 350);

  final ApiClient _apiClient = AppServices.instance.apiClient;
  final TextEditingController _searchController = TextEditingController();

  Timer? _searchDebounce;
  List<Trip> _trips = <Trip>[];
  String? _selectedOrigin;

  bool _isLoading = true;
  bool _hasLoadedSuccessfully = false;

  bool _hasLoadError = false;
  String _searchQuery = '';

  int _requestGeneration = 0;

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
    unawaited(_loadTrips());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _requestGeneration++;
    _searchController.dispose();
    super.dispose();
  }

  List<String> _availableOrigins() {
    final Set<String> origins = <String>{};
    for (final Trip trip in _trips) {
      final String origin = trip.displayOrigin.trim();
      if (origin.isNotEmpty) {
        origins.add(origin);
      }
    }
    final List<String> sorted = origins.toList()
      ..sort(
        (String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()),
      );
    return sorted;
  }

  List<_QueuedTripItem> _buildQueuedTrips(List<String> availableOrigins) {
    if (_trips.isEmpty) return const <_QueuedTripItem>[];

    final Map<String, List<Trip>> byOrigin = <String, List<Trip>>{};
    for (final Trip trip in _trips) {
      final String originKey = trip.displayOrigin.trim();
      byOrigin.putIfAbsent(originKey, () => <Trip>[]).add(trip);
    }

    final Map<String, int> turnByTripId = <String, int>{};
    final Map<String, int> queueSizeByTripId = <String, int>{};
    final Map<String, String> nextTripIdByOrigin = <String, String>{};

    for (final MapEntry<String, List<Trip>> entry in byOrigin.entries) {
      final List<Trip> ordered = List<Trip>.from(entry.value)
        ..sort((Trip a, Trip b) {
          final int timeCmp = a.effectiveDepartureAt.compareTo(
            b.effectiveDepartureAt,
          );
          if (timeCmp != 0) return timeCmp;
          return a.id.compareTo(b.id);
        });

      queueSizeByTripId[entry.key] = ordered.length;

      String? firstBookableId;
      for (int i = 0; i < ordered.length; i++) {
        final Trip item = ordered[i];
        turnByTripId[item.id] = i + 1;
        if (firstBookableId == null && item.isPotentiallyBookable) {
          firstBookableId = item.id;
        }
      }
      nextTripIdByOrigin[entry.key] = firstBookableId ?? ordered.first.id;
    }

    final String? activeOrigin =
        (_selectedOrigin != null && availableOrigins.contains(_selectedOrigin))
        ? _selectedOrigin
        : null;

    final List<Trip> filtered = activeOrigin == null
        ? List<Trip>.from(_trips)
        : _trips
              .where(
                (Trip t) =>
                    t.displayOrigin.trim().toLowerCase() ==
                    activeOrigin.toLowerCase(),
              )
              .toList();

    filtered.sort((Trip a, Trip b) {
      if (activeOrigin != null) {
        final int turnA = turnByTripId[a.id] ?? 9999;
        final int turnB = turnByTripId[b.id] ?? 9999;
        if (turnA != turnB) return turnA.compareTo(turnB);
      }
      return a.effectiveDepartureAt.compareTo(b.effectiveDepartureAt);
    });

    return filtered
        .map((Trip trip) {
          final String originKey = trip.displayOrigin.trim();
          final int turn = turnByTripId[trip.id] ?? 1;
          final int totalInQueue = queueSizeByTripId[originKey] ?? 1;
          final bool isNext = nextTripIdByOrigin[originKey] == trip.id;

          return _QueuedTripItem(
            trip: trip,
            turnNumber: turn,
            totalInOriginQueue: totalInQueue,
            isNextInOrigin: isNext,
          );
        })
        .toList(growable: false);
  }

  Future<void> _loadTrips({String? search}) async {
    if (!mounted) return;

    final int currentRequest = ++_requestGeneration;
    final String query = (search ?? _searchQuery).trim();

    setState(() {
      _isLoading = true;
      _hasLoadError = false;
    });

    try {
      debugPrint('[SmartTrip Home] Loading trips... search="$query"');
      debugPrint('[SmartTrip Home] API URL: ${_apiClient.baseUrl}');

      final String endpoint = query.isNotEmpty ? 'trips/search' : 'trips';
      final Map<String, dynamic> queryParameters = <String, dynamic>{
        'page': 1,
        'page_size': _pageSize,
        if (query.isNotEmpty) 'search': query,
      };

      final dynamic payload = await _apiClient.get<dynamic>(
        endpoint,
        queryParameters: queryParameters,
      );

      final List<dynamic> records = _extractTripRecords(payload);
      final List<Trip> loadedTrips = <Trip>[];

      for (int index = 0; index < records.length; index++) {
        final dynamic record = records[index];
        if (record is! Map) continue;

        try {
          final Map<String, dynamic> json = Map<String, dynamic>.from(record);
          final Trip trip = Trip.fromJson(json);
          loadedTrips.add(trip);
        } catch (error, stackTrace) {
          debugPrint('[SmartTrip Home] Parsing failed at index $index: $error');
          debugPrintStack(stackTrace: stackTrace);
        }
      }

      if (!mounted || currentRequest != _requestGeneration) {
        return;
      }

      setState(() {
        _trips = List<Trip>.unmodifiable(loadedTrips);
        if (_selectedOrigin != null &&
            !loadedTrips.any(
              (Trip t) =>
                  t.displayOrigin.trim().toLowerCase() ==
                  _selectedOrigin!.toLowerCase(),
            )) {
          _selectedOrigin = null;
        }
        _isLoading = false;
        _hasLoadedSuccessfully = true;
        _hasLoadError = false;
      });
    } catch (error, stackTrace) {
      debugPrint('[SmartTrip Home] Failed to load trips: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted || currentRequest != _requestGeneration) {
        return;
      }

      setState(() {
        _isLoading = false;
        _hasLoadError = true;
      });
    }
  }

  List<dynamic> _extractTripRecords(dynamic response) {
    if (response is List) {
      return response;
    }

    if (response is! Map) {
      throw const FormatException(
        'The trips API returned an unsupported response format.',
      );
    }

    dynamic records =
        response['items'] ??
        response['trips'] ??
        response['results'] ??
        response['data'];

    if (records is List) {
      return records;
    }

    if (records is Map) {
      records =
          records['items'] ??
          records['trips'] ??
          records['results'] ??
          records['data'];

      if (records is List) {
        return records;
      }
    }

    throw const FormatException(
      'The trips API response does not contain a valid trip list.',
    );
  }

  void _onSearchChanged(String value) {
    final String normalized = value.trim();
    if (_searchQuery == normalized) return;

    setState(() {
      _searchQuery = normalized;
    });

    _searchDebounce?.cancel();
    _searchDebounce = Timer(_searchDebounceDuration, () {
      if (!mounted) return;
      unawaited(_loadTrips(search: _searchQuery));
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();

    if (_searchQuery.isEmpty && _selectedOrigin == null) {
      unawaited(_loadTrips(search: ''));
      return;
    }

    setState(() {
      _searchQuery = '';
      _selectedOrigin = null;
    });
    unawaited(_loadTrips(search: ''));
  }

  Future<void> _openAuthScreen() async {
    final Object? result = await Navigator.of(
      context,
    ).pushNamed<Object?>(AppRoutes.login);

    if (!mounted) return;

    final AppLocalizations? l10n = AppLocalizations.of(context);
    if (result == true || AppServices.instance.authService.isAuthenticated) {
      setState(() {});
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              _tr(
                l10n,
                en: 'Signed in to SmartTrip Ethiopia.',
                am: 'ወደ SmartTrip Ethiopia ገብተዋል።',
                om: 'Gara SmartTrip Ethiopia seentaniittu.',
                ti: 'ናብ SmartTrip Ethiopia ኣቲኹም።',
              ),
            ),
          ),
        );
    }
  }

  void _openTripDetails(Trip trip) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext detailContext) {
          return TripDetailsScreen(
            trip: trip,
            bookingService: AppServices.instance.bookingService,
            onBookTrip:
                (BuildContext callbackContext, Trip selectedTrip) async {
                  await Navigator.of(callbackContext).pushNamed<void>(
                    AppRoutes.seatSelection,
                    arguments: SeatSelectionArguments(tripId: selectedTrip.id),
                  );
                },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final AppLocalizations? l10n = AppLocalizations.of(context);
    final bool isAuthenticated =
        AppServices.instance.authService.isAuthenticated;
    final List<String> origins = _availableOrigins();
    final String? activeOrigin =
        (_selectedOrigin != null && origins.contains(_selectedOrigin))
        ? _selectedOrigin
        : null;
    final List<_QueuedTripItem> visibleItems = _buildQueuedTrips(origins);

    final String errorMessage = _tr(
      l10n,
      en: 'Unable to load trips. Check your connection and try again.',
      am: 'ጉዞዎችን መጫን አልተቻለም። ግንኙነትዎን አረጋግጠው እንደገና ይሞክሩ።',
      om: "Imaloota fe'uun hin danda'amne. Walqunnamtii keessan mirkaneessaa irra deebi'ii yaalaa.",
      ti: 'ጉዕዞታት ምጽዓን ኣይተኻእለን። ርክብኩም ኣረጋጊጽኩም ደጊምኩም ፈትኑ።',
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'SmartTrip Ethiopia',
          style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
        ),
        actions: <Widget>[
          const LanguageSwitcherButton(),
          IconButton(
            tooltip: isAuthenticated
                ? _tr(l10n, en: 'Account', am: 'መለያ', om: 'Account', ti: 'ሕሳብ')
                : _tr(l10n, en: 'Sign in', am: 'ግባ', om: 'Seeni', ti: 'እቶ'),
            onPressed: () => unawaited(_openAuthScreen()),
            icon: Icon(
              isAuthenticated
                  ? Icons.account_circle_rounded
                  : Icons.login_rounded,
            ),
          ),
          IconButton(
            tooltip: _tr(
              l10n,
              en: 'Refresh trips',
              am: 'ጉዞዎችን ያድሱ',
              om: 'Imaloota haaromsaa',
              ti: 'ጉዕዞታት ኣሐድስ',
            ),
            onPressed: _isLoading
                ? null
                : () => unawaited(_loadTrips(search: _searchQuery)),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _loadTrips(search: _searchQuery),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _tr(
                          l10n,
                          en: 'Intercity trips across Ethiopia',
                          am: 'በመላው ኢትዮጵያ የከተማ አቋራጭ ጉዞዎች',
                          om: 'Imala gidduu magaalaa Itoophiyaa keessatti',
                          ti: 'ኣብ ምሉእ ኢትዮጵያ ጉዕዞታት ካብ ከተማ ናብ ከተማ',
                        ),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _tr(
                          l10n,
                          en: 'View multiple departures from one origin and check each bus turn.',
                          am: 'ከአንድ መነሻ የሚነሱ በርካታ ጉዞዎችን ይመልከቱ እና የእያንዳንዱን አውቶቡስ ተራ ያረጋግጡ።',
                          om: "Ka'umsa tokko irraa imala baay'ee ilaalaa dabaree baasii tokkoon tokkoo mirkaneessaa.",
                          ti: 'ካብ ሓደ መበገሲ ዝብገሱ ብዙሓት ጉዕዞታት ርኣዩ እሞ ተራ ነፍሲ ወከፍ ኣውቶቡስ ኣረጋግጹ።',
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 18),
                      _buildSearchField(theme, l10n),
                      if (origins.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 14),
                        _buildOriginFilterBar(
                          theme,
                          origins,
                          activeOrigin,
                          l10n,
                        ),
                      ],
                      if (activeOrigin != null &&
                          visibleItems.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 14),
                        _buildOriginQueueBanner(
                          theme,
                          origin: activeOrigin,
                          items: visibleItems,
                          l10n: l10n,
                        ),
                      ],
                      const SizedBox(height: 20),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              activeOrigin == null
                                  ? _tr(
                                      l10n,
                                      en: 'Available trips & turns',
                                      am: 'ያሉ ጉዞዎች እና ተራዎች',
                                      om: 'Imalootaafi dabaree jiran',
                                      ti: 'ዘለዉ ጉዕዞታትን ተራታትን',
                                    )
                                  : _tr(
                                      l10n,
                                      en: '$activeOrigin departures (${visibleItems.length})',
                                      am: 'የ$activeOrigin መነሻዎች (${visibleItems.length})',
                                      om: "Ka'umsa $activeOrigin (${visibleItems.length})",
                                      ti: 'መበገሲ $activeOrigin (${visibleItems.length})',
                                    ),
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (!_isLoading && !_hasLoadError)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primaryContainer,
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Text(
                                '${visibleItems.length}',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colors.onPrimaryContainer,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (_isLoading && !_hasLoadedSuccessfully)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _LoadingState(l10n: l10n),
                )
              else if (_hasLoadError && !_hasLoadedSuccessfully)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _ErrorState(
                    message: errorMessage,
                    onRetry: () => unawaited(_loadTrips(search: _searchQuery)),
                    l10n: l10n,
                  ),
                )
              else if (visibleItems.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyState(
                    hasSearchQuery:
                        _searchQuery.isNotEmpty || activeOrigin != null,
                    onClearSearch: _clearSearch,
                    onRetry: () => unawaited(_loadTrips(search: _searchQuery)),
                    l10n: l10n,
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate((
                      BuildContext context,
                      int index,
                    ) {
                      final _QueuedTripItem item = visibleItems[index];

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _TripCard(
                          item: item,
                          l10n: l10n,
                          onTap: () => _openTripDetails(item.trip),
                        ),
                      );
                    }, childCount: visibleItems.length),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOriginFilterBar(
    ThemeData theme,
    List<String> origins,
    String? activeOrigin,
    AppLocalizations? l10n,
  ) {
    final ColorScheme colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          _tr(
            l10n,
            en: 'Select origin station / city',
            am: 'የመነሻ ጣቢያ ወይም ከተማ ይምረጡ',
            om: "Buufata ykn magaalaa ka'umsaa filadhaa",
            ti: 'ጣብያ ወይ ከተማ መበገሲ ምረጹ',
          ),
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: origins.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (BuildContext context, int index) {
              if (index == 0) {
                final bool selected = activeOrigin == null;
                return ChoiceChip(
                  label: Text(
                    _tr(
                      l10n,
                      en: 'All origins',
                      am: 'ሁሉም መነሻዎች',
                      om: "Ka'umsa hunda",
                      ti: 'ኩሉ መበገሲታት',
                    ),
                  ),
                  selected: selected,
                  onSelected: (_) {
                    setState(() {
                      _selectedOrigin = null;
                    });
                  },
                );
              }

              final String origin = origins[index - 1];
              final int count = _trips
                  .where(
                    (Trip t) =>
                        t.displayOrigin.trim().toLowerCase() ==
                        origin.toLowerCase(),
                  )
                  .length;
              final bool selected =
                  activeOrigin?.toLowerCase() == origin.toLowerCase();

              return ChoiceChip(
                label: Text('$origin ($count)'),
                selected: selected,
                onSelected: (_) {
                  setState(() {
                    _selectedOrigin = selected ? null : origin;
                  });
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOriginQueueBanner(
    ThemeData theme, {
    required String origin,
    required List<_QueuedTripItem> items,
    required AppLocalizations? l10n,
  }) {
    final ColorScheme colors = theme.colorScheme;
    final _QueuedTripItem nextItem = items.firstWhere(
      (_QueuedTripItem i) => i.isNextInOrigin,
      orElse: () => items.first,
    );

    final String busLabel = items.length == 1
        ? _tr(l10n, en: 'bus', am: 'አውቶቡስ', om: 'baasii', ti: 'ኣውቶቡስ')
        : _tr(l10n, en: 'buses', am: 'አውቶቡሶች', om: 'baasota', ti: 'ኣውቶቡሳት');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.format_list_numbered_rounded, color: colors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _tr(
                    l10n,
                    en: '$origin · ${items.length} $busLabel in departure queue',
                    am: '$origin · ${items.length} $busLabel በመነሻ ተራ ላይ',
                    om: '$origin · $busLabel ${items.length} tarree ka\'umsaa keessa',
                    ti: '$origin · ${items.length} $busLabel ኣብ ተራ መበገሲ',
                  ),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _tr(
                    l10n,
                    en: 'Next turn: #${nextItem.turnNumber} → ${nextItem.trip.displayDestination} at ${_formatDateTime(nextItem.trip.effectiveDepartureAt)}',
                    am: 'ቀጣይ ተራ፡ #${nextItem.turnNumber} → ${nextItem.trip.displayDestination} በ${_formatDateTime(nextItem.trip.effectiveDepartureAt)}',
                    om: "Dabaree itti aanu: #${nextItem.turnNumber} → ${nextItem.trip.displayDestination} sa'aatii ${_formatDateTime(nextItem.trip.effectiveDepartureAt)}",
                    ti: 'ቀጻሊ ተራ፡ #${nextItem.turnNumber} → ${nextItem.trip.displayDestination} ብ${_formatDateTime(nextItem.trip.effectiveDepartureAt)}',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(ThemeData theme, AppLocalizations? l10n) {
    final ColorScheme colors = theme.colorScheme;

    return TextField(
      controller: _searchController,
      onChanged: _onSearchChanged,
      onSubmitted: (String value) {
        _searchDebounce?.cancel();
        final String normalized = value.trim();
        setState(() {
          _searchQuery = normalized;
        });
        unawaited(_loadTrips(search: normalized));
      },
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: _tr(
          l10n,
          en: 'Search city, route, bus operator or status',
          am: 'ከተማ፣ መስመር፣ የአውቶቡስ አስተናጋጅ ወይም ሁኔታ ይፈልጉ',
          om: 'Magaalaa, daandii, hojjettuu baasii ykn haala barbaadaa',
          ti: 'ከተማ፡ መስመር፡ መካየዲ ኣውቶቡስ ወይ ኩነታት ድለዩ',
        ),
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: (_searchQuery.isNotEmpty || _selectedOrigin != null)
            ? IconButton(
                tooltip: _tr(
                  l10n,
                  en: 'Clear search & filter',
                  am: 'ፍለጋ እና ማጣሪያ አጽዳ',
                  om: 'Barbaachaafi calaltuu haqi',
                  ti: 'ምድላይን መጻረዪን ኣጽሪ',
                ),
                onPressed: _clearSearch,
                icon: const Icon(Icons.close_rounded),
              )
            : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colors.primary, width: 1.6),
        ),
        filled: true,
        fillColor: colors.surface,
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.item, required this.onTap, this.l10n});

  final _QueuedTripItem item;
  final VoidCallback onTap;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final Trip trip = item.trip;

    final String departure = trip.displayOrigin;
    final String arrival = trip.displayDestination;
    final String operatorLabel = trip.displayOperator;
    final String vehicleLabel = trip.displayVehicle;
    final String turnText = _HomeScreenState._tr(
      l10n,
      en: 'Turn #${item.turnNumber} of ${item.totalInOriginQueue} from $departure',
      am: 'ተራ #${item.turnNumber} ከ${item.totalInOriginQueue} (ከ$departure)',
      om: "Dabaree #${item.turnNumber} kan ${item.totalInOriginQueue} keessaa ($departure irraa)",
      ti: 'ተራ #${item.turnNumber} ካብ ${item.totalInOriginQueue} (ካብ $departure)',
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: item.isNextInOrigin
              ? colors.primary.withValues(alpha: 0.65)
              : colors.outlineVariant.withValues(alpha: 0.75),
          width: item.isNextInOrigin ? 1.4 : 1.0,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: colors.secondaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      turnText,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSecondaryContainer,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (item.isNextInOrigin)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _HomeScreenState._tr(
                          l10n,
                          en: 'NEXT TURN',
                          am: 'ቀጣይ ተራ',
                          om: 'DABAREE ITTI AANU',
                          ti: 'ቀጻሊ ተራ',
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onPrimary,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.directions_bus_rounded,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '$departure → $arrival',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$operatorLabel · $vehicleLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_HomeScreenState._tr(l10n, en: 'Departure', am: 'የመነሻ ሰዓት', om: "Sa'aatii ka'umsaa", ti: 'ሰዓት መበገሲ')}: ${_formatDateTime(trip.effectiveDepartureAt)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusPill(status: trip.status, l10n: l10n),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _CardInformation(
                      icon: Icons.payments_outlined,
                      label: _HomeScreenState._tr(
                        l10n,
                        en: 'Fare',
                        am: 'ክፍያ',
                        om: 'Kaffaltii',
                        ti: 'ክፍሊት',
                      ),
                      value: _formatFare(trip.fare, trip.currency),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _CardInformation(
                      icon: Icons.event_seat_outlined,
                      label: _HomeScreenState._tr(
                        l10n,
                        en: 'Available seats',
                        am: 'ክፍት መቀመጫዎች',
                        om: 'Teessoowwan banaa',
                        ti: 'ክፉት መናበሪታት',
                      ),
                      value: trip.availableSeats > 0
                          ? _HomeScreenState._tr(
                              l10n,
                              en: '${trip.availableSeats} seats left',
                              am: '${trip.availableSeats} መቀመጫ ቀርቷል',
                              om: 'Teessoo ${trip.availableSeats}tu hafe',
                              ti: '${trip.availableSeats} መናበሪ ተሪፉ',
                            )
                          : _HomeScreenState._tr(
                              l10n,
                              en: 'Sold out',
                              am: 'ተጠናቋል',
                              om: 'Dhumateera',
                              ti: 'ተወዲኡ',
                            ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  onPressed: onTap,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: Text(
                    _HomeScreenState._tr(
                      l10n,
                      en: 'Select seats & details',
                      am: 'መቀመጫ እና ዝርዝር ይምረጡ',
                      om: 'Teessoofi bal\'ina filadhaa',
                      ti: 'መናበሪን ዝርዝርን ምረጹ',
                    ),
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

class _CardInformation extends StatelessWidget {
  const _CardInformation({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 20, color: colors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, this.l10n});

  final Object status;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    final String normalized = status.toString().split('.').last.toLowerCase();

    final bool isUnavailable =
        normalized == 'cancelled' ||
        normalized == 'canceled' ||
        normalized == 'completed' ||
        normalized == 'full' ||
        normalized == 'departed' ||
        normalized == 'arrived';

    final Color foreground = isUnavailable ? colors.error : colors.primary;

    return Container(
      constraints: const BoxConstraints(maxWidth: 120),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        _humanizeStatus(status, l10n),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState({this.l10n});

  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          CircularProgressIndicator(color: colors.primary),
          const SizedBox(height: 14),
          Text(
            _HomeScreenState._tr(
              l10n,
              en: 'Loading trips...',
              am: 'ጉዞዎችን በመጫን ላይ...',
              om: "Imaloota fe'aa jira...",
              ti: 'ጉዕዞታት ኣብ ምጽዓን...',
            ),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry, this.l10n});

  final String message;
  final VoidCallback onRetry;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.error_outline_rounded, size: 48, color: colors.error),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(
              _HomeScreenState._tr(
                l10n,
                en: 'Retry',
                am: 'እንደገና ይሞክሩ',
                om: "Irra deebi'ii yaalaa",
                ti: 'ደጊምኩም ፈትኑ',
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
    required this.hasSearchQuery,
    required this.onClearSearch,
    required this.onRetry,
    this.l10n,
  });

  final bool hasSearchQuery;
  final VoidCallback onClearSearch;
  final VoidCallback onRetry;
  final AppLocalizations? l10n;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.directions_bus_outlined,
            size: 48,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            hasSearchQuery
                ? _HomeScreenState._tr(
                    l10n,
                    en: 'No matching trips found',
                    am: 'የሚዛመዱ ጉዞዎች አልተገኙም',
                    om: 'Imalli walsimu hin argamne',
                    ti: 'ዝሰማምዑ ጉዕዞታት ኣይተረኽቡን',
                  )
                : _HomeScreenState._tr(
                    l10n,
                    en: 'No trips available right now',
                    am: 'በአሁኑ ሰዓት ምንም ጉዞ የለም',
                    om: 'Yeroo ammaa imalli hin jiru',
                    ti: 'ሕጂ ዝኾነ ጉዕዞ የለን',
                  ),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasSearchQuery
                ? _HomeScreenState._tr(
                    l10n,
                    en: 'Try a different city, origin filter, or clear your search.',
                    am: 'ሌላ ከተማ ወይም መነሻ ይሞክሩ፣ ወይም ፍለጋዎን ያጽዱ።',
                    om: "Magaalaa ykn ka'umsa biraa yaalaa, ykn barbaacha keessan haqaa.",
                    ti: 'ካልእ ከተማ ወይ መበገሲ ፈትኑ፡ ወይ ምድላይኩም ኣጽርዩ።',
                  )
                : _HomeScreenState._tr(
                    l10n,
                    en: 'Pull down to refresh or check again shortly.',
                    am: 'ለማደስ ወደ ታች ይጎትቱ ወይም ከጥቂት ጊዜ በኋላ እንደገና ይሞክሩ።',
                    om: "Haaromsuuf gad harkisaa ykn yeroo muraasa booda deebi'aa ilaalaa.",
                    ti: 'ንምሕዳስ ንታሕቲ ስሓቡ ወይ ድሕሪ ቁሩብ ግዜ ደጊምኩም ርኣዩ።',
                  ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          hasSearchQuery
              ? OutlinedButton.icon(
                  onPressed: onClearSearch,
                  icon: const Icon(Icons.clear_all_rounded),
                  label: Text(
                    _HomeScreenState._tr(
                      l10n,
                      en: 'Clear filters',
                      am: 'ማጣሪያ አጽዳ',
                      om: 'Calaltuu haqi',
                      ti: 'መጻረዪ ኣጽሪ',
                    ),
                  ),
                )
              : OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(
                    _HomeScreenState._tr(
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

String _formatFare(double fare, String? currency) {
  final String fixed = fare.toStringAsFixed(2);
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

  final String curr = (currency ?? 'ETB').trim().isEmpty
      ? 'ETB'
      : currency!.trim();
  return '${buffer.toString()}.${parts[1]} $curr';
}

String _humanizeStatus(Object status, AppLocalizations? l10n) {
  final String norm = status.toString().split('.').last.toLowerCase();
  if (norm == 'scheduled' || norm == 'active' || norm == 'open') {
    return _HomeScreenState._tr(
      l10n,
      en: 'Scheduled',
      am: 'የተመደበ',
      om: 'Sagantaa qabu',
      ti: 'ዝተመደበ',
    );
  }
  if (norm == 'boarding') {
    return _HomeScreenState._tr(
      l10n,
      en: 'Boarding',
      am: 'በመሳፈር ላይ',
      om: 'Yaabbachaa jira',
      ti: 'ኣብ ምስፋር',
    );
  }
  if (norm == 'departed') {
    return _HomeScreenState._tr(
      l10n,
      en: 'Departed',
      am: 'ተነስቷል',
      om: 'Ka\'eera',
      ti: 'ተበጊሱ',
    );
  }
  if (norm == 'arrived' || norm == 'completed') {
    return _HomeScreenState._tr(
      l10n,
      en: 'Completed',
      am: 'ተጠናቋል',
      om: 'Xumurameera',
      ti: 'ተዛዚሙ',
    );
  }
  if (norm == 'cancelled' || norm == 'canceled') {
    return _HomeScreenState._tr(
      l10n,
      en: 'Cancelled',
      am: 'የተሰረዘ',
      om: 'Haqameera',
      ti: 'ዝተሰረዘ',
    );
  }
  if (norm == 'full' || norm == 'sold_out') {
    return _HomeScreenState._tr(
      l10n,
      en: 'Full',
      am: 'ሞልቷል',
      om: 'Guuteera',
      ti: 'መሊኡ',
    );
  }
  final String raw = status.toString().split('.').last.replaceAll('_', ' ');
  if (raw.isEmpty) {
    return _HomeScreenState._tr(
      l10n,
      en: 'Active',
      am: 'ንቁ',
      om: 'Hojiirra jira',
      ti: 'ንጡፍ',
    );
  }
  return raw[0].toUpperCase() + raw.substring(1);
}
