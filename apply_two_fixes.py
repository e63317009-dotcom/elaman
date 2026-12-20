from pathlib import Path

main_path = Path(r"mobile\lib\main.dart")
text = main_path.read_text(encoding="utf-8")

# 1. Import DriverDashboardScreen right after the first import statement
driver_import = "import 'screens/driver_dashboard_screen.dart';"
if driver_import not in text:
    lines = text.splitlines(keepends=True)
    inserted = False
    for i, line in enumerate(lines):
        if line.startswith("import '") or line.startswith('import "'):
            lines.insert(i + 1, driver_import + "\n")
            inserted = True
            break
    assert inserted, "No import statement found in main.dart"
    text = "".join(lines)

# 2. Helper to detect driver role in payload or cached user/session
driver_helper = """
bool _isDriverLoginPayload(Object? payload, AppServices services) {
  final Set<String> roles = <String>{};

  void collectRole(dynamic source) {
    if (source == null) return;
    if (source is Map) {
      final dynamic directRole = source['role'] ?? source['user_role'];
      if (directRole != null && directRole.toString().trim().isNotEmpty) {
        roles.add(directRole.toString().trim().toLowerCase());
      }
      final dynamic nestedUser = source['user'];
      if (nestedUser is Map) {
        final dynamic uRole = nestedUser['role'] ?? nestedUser['user_role'];
        if (uRole != null && uRole.toString().trim().isNotEmpty) {
          roles.add(uRole.toString().trim().toLowerCase());
        }
      }
    }
  }

  collectRole(payload);
  try {
    final dynamic cached = (services.authService as dynamic).currentUser;
    collectRole(cached);
  } catch (_) {}

  return roles.contains('driver');
}
"""

if "bool _isDriverLoginPayload(" not in text:
    target_fn = "bool _isAdminLoginPayload("
    assert target_fn in text, "_isAdminLoginPayload not found in main.dart"
    text = text.replace(target_fn, driver_helper + "\n" + target_fn, 1)

# 3. Route driver login to DriverDashboardScreen
old_login_block = """        onLoginSuccess: (Object? payload) {
          if (!context.mounted) return;
          final String targetRoute = _isAdminLoginPayload(payload, services)
              ? AppRoutes.management
              : AppRoutes.home;
          Navigator.of(context).pushNamedAndRemoveUntil(
            targetRoute,
            (Route<dynamic> route) => false,
          );
        },"""

new_login_block = """        onLoginSuccess: (Object? payload) {
          if (!context.mounted) return;
          if (_isDriverLoginPayload(payload, services)) {
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute<void>(
                builder: (_) => const DriverDashboardScreen(),
              ),
              (Route<dynamic> route) => false,
            );
            return;
          }
          final String targetRoute = _isAdminLoginPayload(payload, services)
              ? AppRoutes.management
              : AppRoutes.home;
          Navigator.of(context).pushNamedAndRemoveUntil(
            targetRoute,
            (Route<dynamic> route) => false,
          );
        },"""

assert old_login_block in text, "Login success block not found in main.dart"
text = text.replace(old_login_block, new_login_block, 1)

# 4. Show 'Account created successfully' clearly on registration success
old_reg_block = """        onRegistrationSuccess: (_) {
          if (!context.mounted) return;

          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Account created. Please sign in to continue.'),
              ),
            );

          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop(true);
          } else {
            Navigator.of(context).pushReplacementNamed(AppRoutes.login);
          }
        },"""

new_reg_block = """        onRegistrationSuccess: (_) {
          if (!context.mounted) return;

          final NavigatorState nav = Navigator.of(context);
          final BuildContext? toastContext = nav.overlay?.context;
          if (toastContext != null) {
            ScaffoldMessenger.of(toastContext)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text('Account created successfully'),
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 3),
                ),
              );
          }

          if (nav.canPop()) {
            nav.pop(true);
          } else {
            nav.pushReplacementNamed(AppRoutes.login);
          }
        },"""

assert old_reg_block in text, "Registration success block not found in main.dart"
text = text.replace(old_reg_block, new_reg_block, 1)

main_path.write_text(text, encoding="utf-8")
print("Applied registration message and driver login routing fixes.")