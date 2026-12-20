from pathlib import Path
import re

main_path = Path(r"mobile\lib\main.dart")
content = main_path.read_text(encoding="utf-8")

new_fn = """bool _isDriverLoginPayload(Object? payload, AppServices services) {
  final Set<String> roles = <String>{};

  void addRoleValue(dynamic rawRole) {
    if (rawRole == null) return;
    if (rawRole is Map) {
      for (final String key in const <String>['name', 'slug', 'value', 'role']) {
        final dynamic nested = rawRole[key];
        if (nested != null && nested.toString().trim().isNotEmpty) {
          roles.add(nested.toString().trim().toLowerCase());
        }
      }
      return;
    }
    if (rawRole is Iterable) {
      for (final dynamic item in rawRole) {
        addRoleValue(item);
      }
      return;
    }
    final String normalized = rawRole.toString().trim().toLowerCase();
    if (normalized.isNotEmpty) {
      roles.add(normalized);
    }
  }

  void collectRole(dynamic source) {
    if (source == null) return;
    if (source is Map) {
      for (final String key in const <String>[
        'role',
        'user_role',
        'role_name',
        'user_type',
        'userType',
        'account_type',
        'roles',
      ]) {
        if (source.containsKey(key)) {
          addRoleValue(source[key]);
        }
      }
      for (final String nestedKey in const <String>['user', 'data', 'profile']) {
        final dynamic nestedObj = source[nestedKey];
        if (nestedObj is Map) {
          collectRole(nestedObj);
        }
      }
    }
  }

  collectRole(payload);
  try {
    final dynamic cached = (services.authService as dynamic).currentUser;
    collectRole(cached);
  } catch (_) {}

  return roles.any(
    (String r) =>
        r == 'driver' ||
        r == 'bus_driver' ||
        r == 'driver_account' ||
        r.startsWith('driver'),
  );
}"""

pattern = re.compile(
    r"bool _isDriverLoginPayload\(Object\? payload, AppServices services\) \{.*?\n\}",
    re.DOTALL,
)

if pattern.search(content):
    updated = pattern.sub(lambda _: new_fn, content, count=1)
    main_path.write_text(updated, encoding="utf-8")
    print("Patched _isDriverLoginPayload in mobile\\lib\\main.dart")
else:
    print("Could not find _isDriverLoginPayload in mobile\\lib\\main.dart")