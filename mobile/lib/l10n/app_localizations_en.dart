// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'SmartTrip Ethiopia';

  @override
  String get homeHeadline => 'Intercity trips across Ethiopia';

  @override
  String get homeSubtitle =>
      'View multiple departures from one origin and check each bus turn.';

  @override
  String get selectOrigin => 'Select origin station / city';

  @override
  String get allOrigins => 'All origins';

  @override
  String get availableTripsAndTurns => 'Available trips & turns';

  @override
  String originDeparturesCount(String origin, int count) {
    return '$origin departures ($count)';
  }

  @override
  String originQueueSummary(String origin, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count buses',
      one: '1 bus',
    );
    return '$origin · $_temp0 in departure queue';
  }

  @override
  String nextTurnBanner(int turn, String destination, String departureTime) {
    return 'Next turn: #$turn → $destination at $departureTime';
  }

  @override
  String turnOfFromOrigin(int turn, int total, String origin) {
    return 'Turn #$turn of $total from $origin';
  }

  @override
  String get nextTurnBadge => 'NEXT TURN';

  @override
  String departureLabel(String time) {
    return 'Departure: $time';
  }

  @override
  String get fareLabel => 'Fare';

  @override
  String get availableSeatsLabel => 'Available seats';

  @override
  String seatsLeftCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seats left',
      one: '1 seat left',
    );
    return '$_temp0';
  }

  @override
  String get soldOutLabel => 'Sold out';

  @override
  String get selectSeatsAndDetails => 'Select seats & details';

  @override
  String get searchHint => 'Search city, route, bus operator or status';

  @override
  String get refreshTrips => 'Refresh trips';

  @override
  String get accountTooltip => 'Account';

  @override
  String get signInTooltip => 'Sign in';

  @override
  String get clearSearchAndFilter => 'Clear search & filter';

  @override
  String get clearFilters => 'Clear filters';

  @override
  String get findingTrips => 'Finding your trips...';

  @override
  String get connectingBackend => 'Connecting to SmartTrip Ethiopia';

  @override
  String get unableToLoadTripsTitle => 'Unable to load trips';

  @override
  String unableToLoadTripsMessage(String error) {
    return 'Unable to load trips: $error';
  }

  @override
  String get tryAgain => 'Try again';

  @override
  String get noMatchingTripsTitle => 'No matching trips';

  @override
  String get noTripsAvailableTitle => 'No trips available';

  @override
  String get noMatchingTripsMessage =>
      'Try a different city, route, bus operator, or origin filter.';

  @override
  String get noTripsAvailableMessage =>
      'There are no trips to display right now. Please check again later.';

  @override
  String get signedInSnackBar => 'Signed in to SmartTrip Ethiopia.';
}
