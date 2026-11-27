library;

/// SmartTrip Ethiopia
/// User Domain Model
///
/// File: lib/models/user.dart
///
/// Responsibilities:
/// - Represent authenticated application users.
/// - Parse FastAPI JSON responses.
/// - Serialize user data.
/// - Support user profile management.
/// - Provide account and role information.
///
/// Backend conventions:
/// - PostgreSQL UUID-compatible identifiers.
/// - FastAPI / Pydantic JSON.
/// - snake_case JSON keys.
/// - camelCase Dart properties.
///
/// Security:
/// - Never stores passwords.
/// - Never stores authentication tokens.
/// - Authorization must always be enforced by the backend.

const Object _userUnset = Object();

class User {
  // -------------------------------------------------------------------------
  // IDENTIFICATION
  // -------------------------------------------------------------------------

  final String id;

  final String email;

  final String? username;

  // -------------------------------------------------------------------------
  // PERSONAL INFORMATION
  // -------------------------------------------------------------------------

  final String? fullName;

  final String? phoneNumber;

  final String? profileImageUrl;

  // -------------------------------------------------------------------------
  // ACCOUNT INFORMATION
  // -------------------------------------------------------------------------

  final String? role;

  final bool isActive;

  final bool isVerified;

  // -------------------------------------------------------------------------
  // AUDIT INFORMATION
  // -------------------------------------------------------------------------

  final DateTime? createdAt;

  final DateTime? updatedAt;

  // -------------------------------------------------------------------------
  // CONSTRUCTOR
  // -------------------------------------------------------------------------

  const User({
    required this.id,
    required this.email,
    this.username,
    this.fullName,
    this.phoneNumber,
    this.profileImageUrl,
    this.role,
    this.isActive = true,
    this.isVerified = false,
    this.createdAt,
    this.updatedAt,
  });

  // -------------------------------------------------------------------------
  // DISPLAY HELPERS
  // -------------------------------------------------------------------------

  /// Returns the best available name for displaying in the application.
  String get displayName {
    final name = fullName?.trim();

    if (name != null && name.isNotEmpty) {
      return name;
    }

    final user = username?.trim();

    if (user != null && user.isNotEmpty) {
      return user;
    }

    return email.split('@').first;
  }

  /// Returns the user's initials.
  String get initials {
    final name = displayName.trim();

    if (name.isEmpty) return 'U';

    final parts = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) return 'U';

    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }

    return '${parts.first.substring(0, 1)}'
            '${parts.last.substring(0, 1)}'
        .toUpperCase();
  }

  /// Whether the user has a profile image.
  bool get hasProfileImage {
    final image = profileImageUrl?.trim();

    return image != null && image.isNotEmpty;
  }

  /// Whether the user has a usable email address.
  bool get hasEmail => email.trim().isNotEmpty;

  /// Whether the user has a registered phone number.
  bool get hasPhoneNumber {
    final phone = phoneNumber?.trim();

    return phone != null && phone.isNotEmpty;
  }

  // -------------------------------------------------------------------------
  // ROLE HELPERS
  // -------------------------------------------------------------------------

  String get normalizedRole => role?.trim().toLowerCase() ?? '';

  bool get isAdmin =>
      normalizedRole == 'admin' ||
      normalizedRole == 'super_admin' ||
      normalizedRole == 'superadmin';

  bool get isOperator =>
      normalizedRole == 'operator' ||
      normalizedRole == 'transport_operator' ||
      normalizedRole == 'company_admin';

  bool get isDriver => normalizedRole == 'driver';

  bool get isPassenger =>
      normalizedRole == 'passenger' || normalizedRole == 'customer';

  bool get canAccessManagement => isAdmin || isOperator;

  // -------------------------------------------------------------------------
  // ACCOUNT STATUS
  // -------------------------------------------------------------------------

  bool get isAccountActive => isActive;

  bool get isAccountVerified => isVerified;

  bool get canUseApplication => isActive && hasEmail;

  // -------------------------------------------------------------------------
  // JSON DESERIALIZATION
  // -------------------------------------------------------------------------

  /// Creates a User from a FastAPI JSON response.
  ///
  /// Supported response examples:
  ///
  /// {
  ///   "id": "uuid",
  ///   "email": "user@example.com",
  ///   "full_name": "Example User",
  ///   "phone_number": "+251900000000",
  ///   "role": "passenger",
  ///   "is_active": true,
  ///   "is_verified": false
  /// }
  ///
  /// Also supports common aliases such as:
  /// name, username, phone, avatar_url and email_verified.

  factory User.fromJson(Map<String, dynamic> json) {
    final data = _unwrapUserJson(json);

    final id = _readRequiredString(data, const ['id', 'user_id']);

    final email = _readRequiredString(data, const ['email']);

    final username = _readNullableString(data, const ['username', 'user_name']);

    final firstName = _readNullableString(data, const [
      'first_name',
      'firstName',
    ]);

    final lastName = _readNullableString(data, const ['last_name', 'lastName']);

    String? fullName = _readNullableString(data, const [
      'full_name',
      'fullName',
      'name',
      'display_name',
    ]);

    if (fullName == null) {
      final combinedName = [
        firstName,
        lastName,
      ].whereType<String>().where((value) => value.isNotEmpty).join(' ');

      if (combinedName.isNotEmpty) {
        fullName = combinedName;
      }
    }

    return User(
      id: id,
      email: email,
      username: username,
      fullName: fullName,
      phoneNumber: _readNullableString(data, const [
        'phone_number',
        'phone',
        'mobile_number',
      ]),
      profileImageUrl: _readNullableString(data, const [
        'profile_image_url',
        'avatar_url',
        'profile_picture',
      ]),
      role: _readRole(data),
      isActive: _readAccountStatus(data),
      isVerified: _readBoolean(data, const [
        'is_verified',
        'email_verified',
        'verified',
      ], defaultValue: false),
      createdAt: _readDateTime(data, const ['created_at', 'createdAt']),
      updatedAt: _readDateTime(data, const ['updated_at', 'updatedAt']),
    );
  }

  // -------------------------------------------------------------------------
  // JSON SERIALIZATION
  // -------------------------------------------------------------------------

  /// Converts the user model to backend-compatible JSON.
  ///
  /// Null optional fields are omitted by default.
  ///
  /// This model intentionally excludes passwords and access tokens.

  Map<String, dynamic> toJson({bool includeNulls = false}) {
    final json = <String, dynamic>{
      'id': id,
      'email': email,
      'username': username,
      'full_name': fullName,
      'phone_number': phoneNumber,
      'profile_image_url': profileImageUrl,
      'role': role,
      'is_active': isActive,
      'is_verified': isVerified,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };

    if (!includeNulls) {
      json.removeWhere((key, value) => value == null);
    }

    return json;
  }

  // -------------------------------------------------------------------------
  // COPY WITH
  // -------------------------------------------------------------------------

  /// Creates an updated immutable user instance.
  ///
  /// Nullable properties can explicitly be cleared by passing null.
  ///
  /// Example:
  /// user.copyWith(fullName: 'New Name')
  ///
  /// Clear a phone number:
  /// user.copyWith(phoneNumber: null)

  User copyWith({
    String? id,
    String? email,
    Object? username = _userUnset,
    Object? fullName = _userUnset,
    Object? phoneNumber = _userUnset,
    Object? profileImageUrl = _userUnset,
    Object? role = _userUnset,
    bool? isActive,
    bool? isVerified,
    Object? createdAt = _userUnset,
    Object? updatedAt = _userUnset,
  }) {
    return User(
      id: id ?? this.id,
      email: email ?? this.email,
      username: identical(username, _userUnset)
          ? this.username
          : username as String?,
      fullName: identical(fullName, _userUnset)
          ? this.fullName
          : fullName as String?,
      phoneNumber: identical(phoneNumber, _userUnset)
          ? this.phoneNumber
          : phoneNumber as String?,
      profileImageUrl: identical(profileImageUrl, _userUnset)
          ? this.profileImageUrl
          : profileImageUrl as String?,
      role: identical(role, _userUnset) ? this.role : role as String?,
      isActive: isActive ?? this.isActive,
      isVerified: isVerified ?? this.isVerified,
      createdAt: identical(createdAt, _userUnset)
          ? this.createdAt
          : createdAt as DateTime?,
      updatedAt: identical(updatedAt, _userUnset)
          ? this.updatedAt
          : updatedAt as DateTime?,
    );
  }

  // -------------------------------------------------------------------------
  // VALIDATION
  // -------------------------------------------------------------------------

  bool get hasValidId => id.trim().isNotEmpty;

  bool get hasValidEmail {
    final value = email.trim();

    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
  }

  /// Performs basic client-side data validation.
  ///
  /// Backend validation remains authoritative.

  List<String> validate() {
    final errors = <String>[];

    if (!hasValidId) {
      errors.add('User ID is required.');
    }

    if (!hasValidEmail) {
      errors.add('A valid email address is required.');
    }

    if (fullName != null && fullName!.trim().length > 150) {
      errors.add('Full name cannot exceed 150 characters.');
    }

    if (username != null && username!.trim().length > 100) {
      errors.add('Username cannot exceed 100 characters.');
    }

    if (phoneNumber != null && phoneNumber!.trim().length > 30) {
      errors.add('Phone number cannot exceed 30 characters.');
    }

    return List.unmodifiable(errors);
  }

  // -------------------------------------------------------------------------
  // EQUALITY
  // -------------------------------------------------------------------------

  @override
  bool operator ==(Object other) {
    return identical(this, other) || other is User && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    return 'User('
        'id: $id, '
        'email: $email, '
        'displayName: $displayName, '
        'role: $role, '
        'isActive: $isActive'
        ')';
  }
}

// =============================================================================
// PRIVATE JSON HELPERS
// =============================================================================

/// Unwraps common FastAPI response structures.
///
/// Supports:
/// { "user": { ... } }
/// { "data": { ... } }
/// { ...user fields... }

Map<String, dynamic> _unwrapUserJson(Map<String, dynamic> json) {
  final user = json['user'];

  if (user is Map) {
    return _convertMap(user);
  }

  final data = json['data'];

  if (data is Map) {
    final nestedUser = data['user'];

    if (nestedUser is Map) {
      return _convertMap(nestedUser);
    }

    return _convertMap(data);
  }

  return json;
}

/// Converts dynamic maps into strongly typed JSON maps.
Map<String, dynamic> _convertMap(Map<dynamic, dynamic> map) {
  return map.map((key, value) => MapEntry(key.toString(), value));
}

/// Returns the first matching JSON value.
dynamic _firstValue(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];

    if (value != null) {
      return value;
    }
  }

  return null;
}

/// Reads a required string value.
String _readRequiredString(Map<String, dynamic> json, List<String> keys) {
  final value = _firstValue(json, keys);

  if (value == null || value.toString().trim().isEmpty) {
    throw FormatException('Missing required user field: ${keys.first}');
  }

  return value.toString().trim();
}

/// Reads an optional string value.
String? _readNullableString(Map<String, dynamic> json, List<String> keys) {
  final value = _firstValue(json, keys);

  if (value == null) return null;

  final result = value.toString().trim();

  return result.isEmpty ? null : result;
}

/// Reads account roles, including a nested role object.
String? _readRole(Map<String, dynamic> json) {
  final value = _firstValue(json, const ['role', 'user_role', 'role_name']);

  if (value is Map) {
    final roleMap = _convertMap(value);

    return _readNullableString(roleMap, const ['name', 'slug', 'value']);
  }

  return value?.toString().trim();
}

/// Reads boolean values safely from JSON.
bool _readBoolean(
  Map<String, dynamic> json,
  List<String> keys, {
  required bool defaultValue,
}) {
  final value = _firstValue(json, keys);

  if (value == null) return defaultValue;

  if (value is bool) return value;

  if (value is num) return value != 0;

  switch (value.toString().toLowerCase().trim()) {
    case 'true':
    case '1':
    case 'yes':
    case 'active':
      return true;

    case 'false':
    case '0':
    case 'no':
    case 'inactive':
      return false;

    default:
      return defaultValue;
  }
}

/// Reads account activation status.
bool _readAccountStatus(Map<String, dynamic> json) {
  final activeValue = _firstValue(json, const ['is_active', 'active']);

  if (activeValue != null) {
    return _readBoolean(json, const [
      'is_active',
      'active',
    ], defaultValue: true);
  }

  final status = _readNullableString(json, const ['status', 'account_status']);

  if (status != null) {
    return status.toLowerCase() == 'active';
  }

  return true;
}

/// Reads ISO-8601 date/time values.
DateTime? _readDateTime(Map<String, dynamic> json, List<String> keys) {
  final value = _firstValue(json, keys);

  if (value == null) return null;

  if (value is DateTime) return value;

  return DateTime.tryParse(value.toString());
}
