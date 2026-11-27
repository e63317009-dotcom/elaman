/// SmartTrip Ethiopia — reusable form validation.
///
/// Centralizes client-side validation for authentication, passenger details,
/// bus bookings, and payment forms.
///
/// Important:
/// Client-side validation improves user experience but does not replace
/// validation and authorization on the FastAPI backend.
abstract final class AppValidators {
  AppValidators._();

  // ---------------------------------------------------------------------------
  // Shared constants
  // ---------------------------------------------------------------------------

  static const int minPasswordLength = 8;
  static const int maxPasswordLength = 128;
  static const int maxNameLength = 100;
  static const int maxEmailLength = 254;
  static const int maxPhoneLength = 20;

  static const int minPassengerCount = 1;
  static const int maxPassengerCount = 50;

  static const String _emailPattern =
      r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@"
      r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"
      r"(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$";

  static final RegExp _emailRegex = RegExp(_emailPattern);

  static final RegExp _nameRegex = RegExp(
    r"^[\p{L}\p{M}][\p{L}\p{M} .'-]*$",
    unicode: true,
  );

  static final RegExp _internationalPhoneRegex = RegExp(r'^\+[1-9]\d{7,14}$');

  static final RegExp _ethiopianPhoneRegex = RegExp(
    r'^(?:\+251|251|0)?9\d{8}$|^(?:\+251|251|0)?7\d{8}$',
  );

  static final RegExp _digitsRegex = RegExp(r'^\d+$');

  // ---------------------------------------------------------------------------
  // Required fields and general text
  // ---------------------------------------------------------------------------

  /// Validates a required text field.
  static String? required(String? value, {String fieldName = 'This field'}) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required.';
    }

    return null;
  }

  /// Validates text length after trimming leading and trailing whitespace.
  static String? textLength(
    String? value, {
    required String fieldName,
    int min = 1,
    int max = 255,
  }) {
    final requiredError = required(value, fieldName: fieldName);

    if (requiredError != null) {
      return requiredError;
    }

    final length = value!.trim().length;

    if (min < 0 || max < min) {
      throw ArgumentError('Invalid text length limits.');
    }

    if (length < min) {
      return '$fieldName must contain at least $min characters.';
    }

    if (length > max) {
      return '$fieldName must not exceed $max characters.';
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Person and passenger names
  // ---------------------------------------------------------------------------

  /// Validates a person's name.
  ///
  /// Supports Unicode letters, including Ethiopian-script names, as well as
  /// spaces, apostrophes, periods, and hyphens.
  static String? name(
    String? value, {
    String fieldName = 'Name',
    int minLength = 2,
    int maxLength = maxNameLength,
  }) {
    final lengthError = textLength(
      value,
      fieldName: fieldName,
      min: minLength,
      max: maxLength,
    );

    if (lengthError != null) {
      return lengthError;
    }

    final normalized = value!.trim();

    if (!_nameRegex.hasMatch(normalized)) {
      return '$fieldName contains invalid characters.';
    }

    if (normalized.contains('  ')) {
      return '$fieldName must not contain consecutive spaces.';
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Email
  // ---------------------------------------------------------------------------

  /// Validates an email address for form submission.
  ///
  /// This is a practical syntax check, not proof that the address exists.
  static String? email(String? value) {
    final requiredError = required(value, fieldName: 'Email address');

    if (requiredError != null) {
      return requiredError;
    }

    final normalized = value!.trim();

    if (normalized.length > maxEmailLength) {
      return 'Email address is too long.';
    }

    if (normalized.contains('..')) {
      return 'Enter a valid email address.';
    }

    if (!_emailRegex.hasMatch(normalized)) {
      return 'Enter a valid email address.';
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Phone numbers
  // ---------------------------------------------------------------------------

  /// Validates an Ethiopian mobile number.
  ///
  /// Accepted examples:
  /// 0912345678
  /// 0712345678
  /// +251912345678
  /// +251712345678
  /// 251912345678
  ///
  /// Spaces and hyphens are normalized before validation.
  static String? ethiopianPhone(String? value) {
    final requiredError = required(value, fieldName: 'Phone number');

    if (requiredError != null) {
      return requiredError;
    }

    final normalized = value!.trim().replaceAll(RegExp(r'[\s()-]'), '');

    if (!_ethiopianPhoneRegex.hasMatch(normalized)) {
      return 'Enter a valid Ethiopian mobile number.';
    }

    return null;
  }

  /// Validates a phone number in international E.164 format.
  ///
  /// Example: +251912345678
  static String? internationalPhone(String? value) {
    final requiredError = required(value, fieldName: 'Phone number');

    if (requiredError != null) {
      return requiredError;
    }

    final normalized = value!.trim();

    if (!_internationalPhoneRegex.hasMatch(normalized)) {
      return 'Enter a valid international phone number.';
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Passwords and authentication
  // ---------------------------------------------------------------------------

  /// Validates a password without trimming or modifying its value.
  ///
  /// Preserving whitespace is important because passwords are exact secrets.
  static String? password(String? value) {
    final requiredError = required(value, fieldName: 'Password');

    if (requiredError != null) {
      return requiredError;
    }

    final passwordValue = value!;

    if (passwordValue.length < minPasswordLength) {
      return 'Password must contain at least '
          '$minPasswordLength characters.';
    }

    if (passwordValue.length > maxPasswordLength) {
      return 'Password must not exceed $maxPasswordLength characters.';
    }

    if (passwordValue.contains('\n') ||
        passwordValue.contains('\r') ||
        passwordValue.contains('\u0000')) {
      return 'Password contains unsupported characters.';
    }

    return null;
  }

  /// Optional stronger password policy for account registration.
  ///
  /// This policy requires a letter and a digit. The backend must apply
  /// a compatible policy if this validator is used by the registration form.
  static String? strongPassword(String? value) {
    final basicError = password(value);

    if (basicError != null) {
      return basicError;
    }

    final passwordValue = value!;

    if (!RegExp(r'[A-Za-z]').hasMatch(passwordValue)) {
      return 'Password must contain at least one English letter.';
    }

    if (!_digitsRegex.hasMatch(passwordValue) &&
        !RegExp(r'\d').hasMatch(passwordValue)) {
      return 'Password must contain at least one number.';
    }

    return null;
  }

  /// Checks that a confirmation field matches the original password.
  static String? confirmPassword({
    required String? passwordValue,
    required String? confirmationValue,
  }) {
    final requiredError = required(
      confirmationValue,
      fieldName: 'Confirm password',
    );

    if (requiredError != null) {
      return requiredError;
    }

    if (passwordValue == null || confirmationValue != passwordValue) {
      return 'Passwords do not match.';
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Booking and passenger quantities
  // ---------------------------------------------------------------------------

  /// Validates a passenger quantity supplied as text.
  static String? passengerCount(String? value) {
    final requiredError = required(value, fieldName: 'Passenger count');

    if (requiredError != null) {
      return requiredError;
    }

    final parsed = int.tryParse(value!.trim());

    if (parsed == null) {
      return 'Enter a whole number of passengers.';
    }

    if (parsed < minPassengerCount || parsed > maxPassengerCount) {
      return 'Passenger count must be between '
          '$minPassengerCount and $maxPassengerCount.';
    }

    return null;
  }

  /// Validates a passenger quantity when the value is already an integer.
  static String? passengerCountValue(int? value) {
    if (value == null) {
      return 'Passenger count is required.';
    }

    if (value < minPassengerCount || value > maxPassengerCount) {
      return 'Passenger count must be between '
          '$minPassengerCount and $maxPassengerCount.';
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Monetary values
  // ---------------------------------------------------------------------------

  /// Validates a non-negative monetary amount supplied as text.
  ///
  /// Allows up to two decimal places, for example:
  /// 100
  /// 100.50
  ///
  /// The payment provider and backend must independently verify the amount,
  /// currency, booking ownership, and transaction status.
  static String? amount(
    String? value, {
    double minimum = 0.01,
    double maximum = 1000000000,
  }) {
    final requiredError = required(value, fieldName: 'Amount');

    if (requiredError != null) {
      return requiredError;
    }

    if (!minimum.isFinite ||
        !maximum.isFinite ||
        minimum < 0 ||
        maximum < minimum) {
      throw ArgumentError('Invalid amount limits.');
    }

    final normalized = value!.trim();

    if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(normalized)) {
      return 'Enter a valid amount with up to two decimal places.';
    }

    final parsed = double.tryParse(normalized);

    if (parsed == null || !parsed.isFinite) {
      return 'Enter a valid monetary amount.';
    }

    if (parsed < minimum) {
      return 'Amount must be at least $minimum.';
    }

    if (parsed > maximum) {
      return 'Amount exceeds the allowed limit.';
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Identifiers and verification codes
  // ---------------------------------------------------------------------------

  /// Validates a non-empty identifier.
  ///
  /// Use for locally entered booking references or similar identifiers.
  /// The server must still verify the identifier and the user's access.
  static String? identifier(
    String? value, {
    String fieldName = 'Identifier',
    int maxLength = 100,
  }) {
    final lengthError = textLength(
      value,
      fieldName: fieldName,
      min: 1,
      max: maxLength,
    );

    if (lengthError != null) {
      return lengthError;
    }

    if (RegExp(r'[\u0000-\u001F\u007F]').hasMatch(value!)) {
      return '$fieldName contains invalid characters.';
    }

    return null;
  }

  /// Validates a numeric one-time verification code.
  static String? verificationCode(String? value, {int length = 6}) {
    final requiredError = required(value, fieldName: 'Verification code');

    if (requiredError != null) {
      return requiredError;
    }

    if (length <= 0) {
      throw ArgumentError.value(length, 'length');
    }

    final normalized = value!.trim();

    if (normalized.length != length || !_digitsRegex.hasMatch(normalized)) {
      return 'Enter the $length-digit verification code.';
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Optional fields
  // ---------------------------------------------------------------------------

  /// Validates an optional email address.
  static String? optionalEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }

    return email(value);
  }

  /// Validates an optional Ethiopian phone number.
  static String? optionalEthiopianPhone(String? value) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }

    return ethiopianPhone(value);
  }

  /// Validates optional free-form text.
  static String? optionalText(
    String? value, {
    required String fieldName,
    int maxLength = 500,
  }) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }

    if (maxLength < 0) {
      throw ArgumentError.value(maxLength, 'maxLength');
    }

    if (value.trim().length > maxLength) {
      return '$fieldName must not exceed $maxLength characters.';
    }

    if (value.contains('\u0000')) {
      return '$fieldName contains invalid characters.';
    }

    return null;
  }
}
