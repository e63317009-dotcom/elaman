// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Tigrinya (`ti`).
class AppLocalizationsTi extends AppLocalizations {
  AppLocalizationsTi([String locale = 'ti']) : super(locale);

  @override
  String get appTitle => 'ስማርትትሪፕ ኢትዮጵያ';

  @override
  String get homeHeadline => 'ኣብ ኢትዮጵያ ካብ ከተማ ናብ ከተማ ዝግበር ጉዕዞታት';

  @override
  String get homeSubtitle => 'ካብ ሓደ መበገሲ ዝብገሳ ብዙሓት ኣውቶቡሳትን ተራ ነፍሲ ወከፈንን ይርኣዩ።';

  @override
  String get selectOrigin => 'መበገሲ ከተማ / መደበር ይምረጹ';

  @override
  String get allOrigins => 'ኩሎም መበገሲታት';

  @override
  String get availableTripsAndTurns => 'ዘለዉ ጉዕዞታትን ተራታትን';

  @override
  String originDeparturesCount(String origin, int count) {
    return 'ካብ $origin ዝብገሱ ($count)';
  }

  @override
  String originQueueSummary(String origin, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ኣውቶቡሳት',
      one: '1 ኣውቶቡስ',
    );
    return '$origin · ኣብ ሰልፊ መበገሲ $_temp0 ኣለዋ';
  }

  @override
  String nextTurnBanner(int turn, String destination, String departureTime) {
    return 'ቀጻሊ ተራ፡ #$turn → $destination ብሰዓት $departureTime';
  }

  @override
  String turnOfFromOrigin(int turn, int total, String origin) {
    return 'ካብ $origin $turnይ ተራ (ካብ $total)';
  }

  @override
  String get nextTurnBadge => 'ቀጻሊ ተራ';

  @override
  String departureLabel(String time) {
    return 'ሰዓት መበገሲ፡ $time';
  }

  @override
  String get fareLabel => 'ዋጋ ቲኬት';

  @override
  String get availableSeatsLabel => 'ክፉት መንበር';

  @override
  String seatsLeftCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count መናብር ተሪፎም',
      one: '1 መንበር ተሪፉ',
    );
    return '$_temp0';
  }

  @override
  String get soldOutLabel => 'ተወዲኡ';

  @override
  String get selectSeatsAndDetails => 'መንበርን ዝርዝርን ምረጽ';

  @override
  String get searchHint => 'ከተማ፣ መስመር፣ ትካል ኣውቶቡስ ወይ ኩነታት ድለ';

  @override
  String get refreshTrips => 'ጉዕዞታት ኣሐድስ';

  @override
  String get accountTooltip => 'ሕሳብ';

  @override
  String get signInTooltip => 'እቶ';

  @override
  String get clearSearchAndFilter => 'ድላይን መጽረይን ኣጽሪ';

  @override
  String get clearFilters => 'መጽረይቲ ኣጽሪ';

  @override
  String get findingTrips => 'ጉዕዞታት ይደለዩ ኣለዉ...';

  @override
  String get connectingBackend => 'ምስ ስማርትትሪፕ ኢትዮጵያ ይተሓሓዝ ኣሎ';

  @override
  String get unableToLoadTripsTitle => 'ጉዕዞታት ምጽዓን ኣይተኻእለን';

  @override
  String unableToLoadTripsMessage(String error) {
    return 'ጉዕዞታት ምጽዓን ኣይተኻእለን፡ $error';
  }

  @override
  String get tryAgain => 'ዳግማይ ፈትን';

  @override
  String get noMatchingTripsTitle => 'ዝሰማማዕ ጉዕዞ የለን';

  @override
  String get noTripsAvailableTitle => 'ዝኾነ ጉዕዞ የለን';

  @override
  String get noMatchingTripsMessage =>
      'ካልእ ከተማ፣ መስመር፣ ትካል ኣውቶቡስ ወይ መበገሲ መጽረይ ይፈትኑ።';

  @override
  String get noTripsAvailableMessage =>
      'ኣብዚ ሕጂ እዋን ዝረኣዩ ጉዕዞታት የለዉን። በጃኹም ጸኒሕኩም ዳግማይ ርኣዩ።';

  @override
  String get signedInSnackBar => 'ናብ ስማርትትሪፕ ኢትዮጵያ ኣቲኹም ኣለኹም።';
}
