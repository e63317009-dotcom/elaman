from pathlib import Path
import re

path = Path(r"mobile\lib\screens\driver_dashboard_screen.dart")
text = path.read_text(encoding="utf-8")

# Fix broken _loadTrips list construction (lines ~275-282)
broken_block_pattern = re.compile(
    r"final List<_DriverTripSchedule> parsed = <_DriverTripSchedule>\[\s*"
    r"\.whereType>\(\)\s*"
    r"\.map\(\s*"
    r"\(Map<dynamic, dynamic> m\) => _DriverTripSchedule\.fromMap\(\s*"
    r"m\.map\(\(Object\? k, Object\? v\) => MapEntry\(k\.toString\(\), v\)\),\s*"
    r"\),\s*"
    r"\),\s*"
    r"\];\s*"
    r"for \(final dynamic item in listSource\) \{\s*"
    r"if \(item is Map\) \{\s*"
    r"parsed\.add\(_DriverTripSchedule\.fromMap\(item\.map\(\(Object\? k, Object\? v\) => MapEntry\(k\.toString\(\), v\)\)\)\);\s*"
    r"\}\s*\}",
    re.DOTALL,
)

clean_block = """final List<_DriverTripSchedule> parsed = <_DriverTripSchedule>[];
        for (final dynamic item in listSource) {
          if (item is Map) {
            parsed.add(
              _DriverTripSchedule.fromMap(
                item.map(
                  (Object? k, Object? v) => MapEntry(k.toString(), v),
                ),
              ),
            );
          }
        }"""

assert broken_block_pattern.search(text), "Broken _loadTrips block not found"
text = broken_block_pattern.sub(clean_block, text, count=1)

# Fix dead_code / dead_null_aware_expression around _postTicketVerification
text = re.sub(
    r"final String lastMsg = \(lastError \?\? ''\)\.toString\(\)\.toLowerCase\(\);",
    "final String lastMsg = lastError.toString().toLowerCase();",
    text,
)
text = re.sub(
    r"throw lastError \?\? StateError\('Ticket verification failed\.'\);",
    "throw lastError;",
    text,
)

path.write_text(text, encoding="utf-8")
print("Fixed remaining issues in driver_dashboard_screen.dart")