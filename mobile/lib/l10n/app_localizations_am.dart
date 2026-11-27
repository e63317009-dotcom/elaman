// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Amharic (`am`).
class AppLocalizationsAm extends AppLocalizations {
  AppLocalizationsAm([String locale = 'am']) : super(locale);

  @override
  String get appTitle => 'ስማርትትሪፕ ኢትዮጵያ';

  @override
  String get homeHeadline => 'በኢትዮጵያ የከተማ ለከተማ ጉዞዎች';

  @override
  String get homeSubtitle => 'ከአንድ መነሻ የሚነሱ በርካታ መኪናዎችን እና የእያንዳንዱን ተራ ይመልከቱ።';

  @override
  String get selectOrigin => 'መነሻ ከተማ / መናሃሪያ ይምረጡ';

  @override
  String get allOrigins => 'ሁሉም መነሻዎች';

  @override
  String get availableTripsAndTurns => 'ያሉ ጉዞዎች እና ተራዎች';

  @override
  String originDeparturesCount(String origin, int count) {
    return 'ከ$origin መነሻዎች ($count)';
  }

  @override
  String originQueueSummary(String origin, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count መኪናዎች',
      one: '1 መኪና',
    );
    return '$origin · በመነሻ ተራ ላይ $_temp0 አሉ';
  }

  @override
  String nextTurnBanner(int turn, String destination, String departureTime) {
    return 'ቀጣይ ተራ፡ #$turn → $destination ($departureTime)';
  }

  @override
  String turnOfFromOrigin(int turn, int total, String origin) {
    return 'ከ$origin $turnኛ ተራ (ከ$total)';
  }

  @override
  String get nextTurnBadge => 'ቀጣይ ተራ';

  @override
  String departureLabel(String time) {
    return 'መነሻ ሰዓት፡ $time';
  }

  @override
  String get fareLabel => 'ዋጋ';

  @override
  String get availableSeatsLabel => 'ክፍት ወንበሮች';

  @override
  String seatsLeftCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ወንበሮች ቀርተዋል',
      one: '1 ወንበር ቀርቷል',
    );
    return '$_temp0';
  }

  @override
  String get soldOutLabel => 'ተጠናቋል';

  @override
  String get selectSeatsAndDetails => 'ወንበር እና ዝርዝር ይምረጡ';

  @override
  String get searchHint => 'ከተማ፣ መስመር፣ የአውቶቡስ ድርጅት ወይም ሁኔታ ይፈልጉ';

  @override
  String get refreshTrips => 'ጉዞዎችን ያድሱ';

  @override
  String get accountTooltip => 'መለያ';

  @override
  String get signInTooltip => 'ይግቡ';

  @override
  String get clearSearchAndFilter => 'ፍለጋ እና ማጣሪያ አጽዳ';

  @override
  String get clearFilters => 'ማጣሪያዎችን አጽዳ';

  @override
  String get findingTrips => 'ጉዞዎችን በመፈለግ ላይ...';

  @override
  String get connectingBackend => 'ከስማርትትሪፕ ኢትዮጵያ ጋር በመገናኘት ላይ';

  @override
  String get unableToLoadTripsTitle => 'ጉዞዎችን መጫን አልተቻለም';

  @override
  String unableToLoadTripsMessage(String error) {
    return 'ጉዞዎችን መጫን አልተቻለም፡ $error';
  }

  @override
  String get tryAgain => 'እንደገና ይሞክሩ';

  @override
  String get noMatchingTripsTitle => 'የሚመሳሰል ጉዞ የለም';

  @override
  String get noTripsAvailableTitle => 'ምንም ጉዞ የለም';

  @override
  String get noMatchingTripsMessage =>
      'ሌላ ከተማ፣ መስመር፣ የአውቶቡስ ድርጅት ወይም የመነሻ ማጣሪያ ይሞክሩ።';

  @override
  String get noTripsAvailableMessage =>
      'በአሁኑ ሰዓት የሚታዩ ጉዞዎች የሉም። እባክዎ ቆይተው እንደገና ይሞክሩ።';

  @override
  String get signedInSnackBar => 'ወደ ስማርትትሪፕ ኢትዮጵያ ገብተዋል።';
}
