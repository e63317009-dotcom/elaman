from pathlib import Path

auth_service_path = Path(r"mobile\lib\services\auth_service.dart")
text = auth_service_path.read_text(encoding="utf-8")

old_payload = (
    "        data: <String, dynamic>{\n"
    "          'full_name': cleanName,\n"
    "          'email': cleanEmail,\n"
    "          'phone': cleanPhone,\n"
    "          'password': password,\n"
    "        },"
)
new_payload = (
    "        data: <String, dynamic>{\n"
    "          'full_name': cleanName,\n"
    "          'email': cleanEmail,\n"
    "          'phone': cleanPhone,\n"
    "          'password': password,\n"
    "          if (cleanRole != null && cleanRole.isNotEmpty)\n"
    "            'role': cleanRole,\n"
    "        },"
)

assert old_payload in text, "Target payload block not found in auth_service.dart"
text = text.replace(old_payload, new_payload, 1)
auth_service_path.write_text(text, encoding="utf-8")
print("Fixed cleanRole usage in auth_service.dart.")