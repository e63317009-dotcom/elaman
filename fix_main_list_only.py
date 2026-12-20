from pathlib import Path
import re

p = Path(r"mobile\lib\main.dart")
s = p.read_text(encoding="utf-8")

s = re.sub(r"(?m)^\s*(?:const|final|var)?\s*List\s*(?:;|=[^;\n]*;)\s*$", "", s)
s = re.sub(r"(?m)^\s*List\s*>\s*[^\n]*$", "", s)
s = re.sub(r"\bList\s*>\s*([A-Za-z0-9_,\s]+?)\s*>\s*(?=[A-Za-z_(\[\s])", lambda m: f"List<{m.group(1).strip()}>", s)
s = re.sub(r"\bMap\s*>\s*([A-Za-z0-9_,\s]+?)\s*>\s*(?=[A-Za-z_({\s])", lambda m: f"Map<{m.group(1).strip()}>", s)

if "import 'dart:core';" not in s and 'import "dart:core";' not in s:
    s = "import 'dart:core';\n" + s

p.write_text(s, encoding="utf-8")
print("FIXED_MAIN_DART_ONLY")