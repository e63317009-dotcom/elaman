from pathlib import Path
import re

p = Path(r"mobile\lib\main.dart")
s = p.read_text(encoding="utf-8-sig")

# Remove any accidental "import 'dart:core';" added at line 1
s = re.sub(r"^\s*import\s+['\"]dart:core['\"];\s*\r?\n", "", s)

# Remove any accidental top-level "List" declaration or broken List line
s = re.sub(r"(?m)^\s*(?:const|final|var)?\s*List\s*(?:;|=[^;\n]*;)\s*$", "", s)
s = re.sub(r"(?m)^\s*List\s*>\s*[^\n]*$", "", s)

# Repair broken List<...> / Map<...> generic syntax if present
s = re.sub(r"\bList\s*>\s*([A-Za-z0-9_,\s]+?)\s*>\s*(?=[A-Za-z_(\[\s])", lambda m: f"List<{m.group(1).strip()}>", s)
s = re.sub(r"\bMap\s*>\s*([A-Za-z0-9_,\s]+?)\s*>\s*(?=[A-Za-z_({\s])", lambda m: f"Map<{m.group(1).strip()}>", s)

# Ensure dart:core is imported cleanly after library/import directives if List is still shadowed
if "List isn't" in s:
    pass

p.write_text(s, encoding="utf-8")
print("FIXED_ONLY_LIST_IN_MAIN")