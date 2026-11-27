import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_am.dart';
import 'app_localizations_en.dart';
import 'app_localizations_om.dart';
import 'app_localizations_ti.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('am'),
    Locale('en'),
    Locale('om'),
    Locale('ti'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'SmartTrip Ethiopia'**
  String get appTitle;

  /// No description provided for @homeHeadline.
  ///
  /// In en, this message translates to:
  /// **'Intercity trips across Ethiopia'**
  String get homeHeadline;

  /// No description provided for @homeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'View multiple departures from one origin and check each bus turn.'**
  String get homeSubtitle;

  /// No description provided for @selectOrigin.
  ///
  /// In en, this message translates to:
  /// **'Select origin station / city'**
  String get selectOrigin;

  /// No description provided for @allOrigins.
  ///
  /// In en, this message translates to:
  /// **'All origins'**
  String get allOrigins;

  /// No description provided for @availableTripsAndTurns.
  ///
  /// In en, this message translates to:
  /// **'Available trips & turns'**
  String get availableTripsAndTurns;

  /// No description provided for @originDeparturesCount.
  ///
  /// In en, this message translates to:
  /// **'{origin} departures ({count})'**
  String originDeparturesCount(String origin, int count);

  /// No description provided for @originQueueSummary.
  ///
  /// In en, this message translates to:
  /// **'{origin} · {count, plural, =1{1 bus} other{{count} buses}} in departure queue'**
  String originQueueSummary(String origin, int count);

  /// No description provided for @nextTurnBanner.
  ///
  /// In en, this message translates to:
  /// **'Next turn: #{turn} → {destination} at {departureTime}'**
  String nextTurnBanner(int turn, String destination, String departureTime);

  /// No description provided for @turnOfFromOrigin.
  ///
  /// In en, this message translates to:
  /// **'Turn #{turn} of {total} from {origin}'**
  String turnOfFromOrigin(int turn, int total, String origin);

  /// No description provided for @nextTurnBadge.
  ///
  /// In en, this message translates to:
  /// **'NEXT TURN'**
  String get nextTurnBadge;

  /// No description provided for @departureLabel.
  ///
  /// In en, this message translates to:
  /// **'Departure: {time}'**
  String departureLabel(String time);

  /// No description provided for @fareLabel.
  ///
  /// In en, this message translates to:
  /// **'Fare'**
  String get fareLabel;

  /// No description provided for @availableSeatsLabel.
  ///
  /// In en, this message translates to:
  /// **'Available seats'**
  String get availableSeatsLabel;

  /// No description provided for @seatsLeftCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 seat left} other{{count} seats left}}'**
  String seatsLeftCount(int count);

  /// No description provided for @soldOutLabel.
  ///
  /// In en, this message translates to:
  /// **'Sold out'**
  String get soldOutLabel;

  /// No description provided for @selectSeatsAndDetails.
  ///
  /// In en, this message translates to:
  /// **'Select seats & details'**
  String get selectSeatsAndDetails;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search city, route, bus operator or status'**
  String get searchHint;

  /// No description provided for @refreshTrips.
  ///
  /// In en, this message translates to:
  /// **'Refresh trips'**
  String get refreshTrips;

  /// No description provided for @accountTooltip.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountTooltip;

  /// No description provided for @signInTooltip.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signInTooltip;

  /// No description provided for @clearSearchAndFilter.
  ///
  /// In en, this message translates to:
  /// **'Clear search & filter'**
  String get clearSearchAndFilter;

  /// No description provided for @clearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get clearFilters;

  /// No description provided for @findingTrips.
  ///
  /// In en, this message translates to:
  /// **'Finding your trips...'**
  String get findingTrips;

  /// No description provided for @connectingBackend.
  ///
  /// In en, this message translates to:
  /// **'Connecting to SmartTrip Ethiopia'**
  String get connectingBackend;

  /// No description provided for @unableToLoadTripsTitle.
  ///
  /// In en, this message translates to:
  /// **'Unable to load trips'**
  String get unableToLoadTripsTitle;

  /// No description provided for @unableToLoadTripsMessage.
  ///
  /// In en, this message translates to:
  /// **'Unable to load trips: {error}'**
  String unableToLoadTripsMessage(String error);

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @noMatchingTripsTitle.
  ///
  /// In en, this message translates to:
  /// **'No matching trips'**
  String get noMatchingTripsTitle;

  /// No description provided for @noTripsAvailableTitle.
  ///
  /// In en, this message translates to:
  /// **'No trips available'**
  String get noTripsAvailableTitle;

  /// No description provided for @noMatchingTripsMessage.
  ///
  /// In en, this message translates to:
  /// **'Try a different city, route, bus operator, or origin filter.'**
  String get noMatchingTripsMessage;

  /// No description provided for @noTripsAvailableMessage.
  ///
  /// In en, this message translates to:
  /// **'There are no trips to display right now. Please check again later.'**
  String get noTripsAvailableMessage;

  /// No description provided for @signedInSnackBar.
  ///
  /// In en, this message translates to:
  /// **'Signed in to SmartTrip Ethiopia.'**
  String get signedInSnackBar;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['am', 'en', 'om', 'ti'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'am':
      return AppLocalizationsAm();
    case 'en':
      return AppLocalizationsEn();
    case 'om':
      return AppLocalizationsOm();
    case 'ti':
      return AppLocalizationsTi();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
