import pathlib, shutil
p = pathlib.Path(r"C:\src\SmartTrip Ethiopia\mobile\lib\screens\auth_screens.dart")
bak = pathlib.Path(str(p) + ".bak")
if not bak.exists():
    shutil.copy2(p, bak)
else:
    shutil.copy2(bak, p)
txt = p.read_text(encoding="utf-8")
txt = txt.replace("label: 'Email address'", "label: 'Email or phone'", 1)
txt = txt.replace("hint: 'you@example.com'", "hint: 'you@example.com or 09...'", 1)
txt = txt.replace("keyboardType: TextInputType.emailAddress,", "keyboardType: TextInputType.text,", 1)
txt = txt.replace("validator: _validateEmail,", "validator: _validateIdentifier,", 1)
start = txt.find("  String? _validateEmail(")
end = txt.find("\n  }", start)
print("FOUND_BLOCK:", start != -1 and end != -1)
if start != -1 and end != -1:
    new_fn = "  String? _validateIdentifier(String? value) {\n    final String input = (value ?? '').trim();\n    if (input.isEmpty) return 'Email or phone number is required.';\n    final bool isEmail = input.contains('@') ^&^& input.contains('.');\n    final String digits = input.replaceAll(RegExp(r'[^0-9]'), '');\n    final bool isPhone = digits.length >= 9 ^&^& digits.length <= 13;\n    if (!isEmail ^&^& !isPhone) return 'Enter a valid email address or phone number.';\n    return null;\n  }"
    txt = txt[:start] + new_fn + txt[end + 4:]
p.write_text(txt, encoding="utf-8")
print("ALL_DONE")
