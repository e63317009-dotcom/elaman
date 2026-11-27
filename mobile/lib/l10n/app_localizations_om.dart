// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Oromo (`om`).
class AppLocalizationsOm extends AppLocalizations {
  AppLocalizationsOm([String locale = 'om']) : super(locale);

  @override
  String get appTitle => 'SmartTrip Itoophiyaa';

  @override
  String get homeHeadline => 'Imala magaalaa gara magaalaa Itoophiyaa keessaa';

  @override
  String get homeSubtitle =>
      'Konkolaattota bakka ka\'umsaa tokkoo ka\'an baay\'ee fi dabaree isaanii ilaalaa.';

  @override
  String get selectOrigin => 'Magaalaa / buufata ka\'umsaa filadhaa';

  @override
  String get allOrigins => 'Ka\'umsa hundaa';

  @override
  String get availableTripsAndTurns => 'Imalawwanii fi dabareewwan jiran';

  @override
  String originDeparturesCount(String origin, int count) {
    return 'Ka\'umsa $origin ($count)';
  }

  @override
  String originQueueSummary(String origin, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'konkolaattota $count',
      one: 'konkolaataa 1',
    );
    return '$origin · Tarree ka\'umsaa keessatti $_temp0 jiru';
  }

  @override
  String nextTurnBanner(int turn, String destination, String departureTime) {
    return 'Dabaree itti aanu: #$turn → $destination sa\'aatii $departureTime';
  }

  @override
  String turnOfFromOrigin(int turn, int total, String origin) {
    return 'Dabaree #$turn kan $total ($origin irraa)';
  }

  @override
  String get nextTurnBadge => 'DABAREE ITTI AANU';

  @override
  String departureLabel(String time) {
    return 'Yeroo ka\'umsaa: $time';
  }

  @override
  String get fareLabel => 'Kaffaltii';

  @override
  String get availableSeatsLabel => 'Teessoo jiru';

  @override
  String seatsLeftCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Teessoo $count haftee jira',
      one: 'Teessoo 1 haftee jira',
    );
    return '$_temp0';
  }

  @override
  String get soldOutLabel => 'Xumurameera';

  @override
  String get selectSeatsAndDetails => 'Teessoo fi ibsa filadhaa';

  @override
  String get searchHint =>
      'Magaalaa, sarara, dhaabbata atoobisii ykn haala barbaadi';

  @override
  String get refreshTrips => 'Imala haaromsi';

  @override
  String get accountTooltip => 'Herrega';

  @override
  String get signInTooltip => 'Seeni';

  @override
  String get clearSearchAndFilter => 'Barbaacha fi calaltuu haqi';

  @override
  String get clearFilters => 'Calaltuu haqi';

  @override
  String get findingTrips => 'Imala barbaadaa jira...';

  @override
  String get connectingBackend =>
      'SmartTrip Itoophiyaa waliin wal qunnamaa jira';

  @override
  String get unableToLoadTripsTitle => 'Imala fe\'uu hin dandeenye';

  @override
  String unableToLoadTripsMessage(String error) {
    return 'Imala fe\'uu hin dandeenye: $error';
  }

  @override
  String get tryAgain => 'Irra deebi\'ii yaali';

  @override
  String get noMatchingTripsTitle => 'Imalli walsimu hin jiru';

  @override
  String get noTripsAvailableTitle => 'Imalli jiru hin jiru';

  @override
  String get noMatchingTripsMessage =>
      'Magaalaa, sarara, dhaabbata atoobisii ykn calaltuu ka\'umsaa biraa yaalaa.';

  @override
  String get noTripsAvailableMessage =>
      'Yeroo ammaa imala agarsiifamu hin jiru. Maaloo booda irra deebi\'ii ilaalaa.';

  @override
  String get signedInSnackBar => 'Gara SmartTrip Itoophiyaa seenaniittu.';
}
