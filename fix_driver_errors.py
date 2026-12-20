from pathlib import Path

path = Path(r"mobile\lib\screens\driver_dashboard_screen.dart")
text = path.read_text(encoding="utf-8")

# Fix List<dynamic> to List<_DriverTripSchedule> and Map<dynamic, dynamic> callback type
text = text.replace(
    "final List<_DriverTripSchedule> parsed = listSource",
    "final List<_DriverTripSchedule> parsed = listSource",
)
text = text.replace(
    ".whereType()\n            .map(\n              (Map m) => _DriverTripSchedule.fromMap(",
    ".whereType>()\n            .map(\n              (Map<dynamic, dynamic> m) => _DriverTripSchedule.fromMap(",
)
text = text.replace(
    ".whereType()\n          .map(\n            (Map item) => _DriverTripInfo.fromMap(",
    ".whereType>()\n          .map(\n            (Map<dynamic, dynamic> item) => _DriverTripInfo.fromMap(",
)

# Fix deprecated DropdownButtonFormField value -> initialValue
text = text.replace(
    "value: _selectedTripIndex,",
    "initialValue: _selectedTripIndex,",
)

# Fix dead_null_aware_expression on non-nullable strings
text = text.replace(
    "final String origin = (map['origin'] ??\n            map['from'] ??\n            map['departure_city'] ??\n            map['origin_city'] ??\n            'Bahir Dar')\n        .toString()\n        .trim();",
    "final String origin = (map['origin'] ?? map['from'] ?? map['departure_city'] ?? map['origin_city'] ?? 'Bahir Dar').toString().trim();",
)
text = text.replace(
    "origin.isEmpty ? 'Bahir Dar' : origin,",
    "origin,",
)
text = text.replace(
    "destination.isEmpty ? 'Addis Ababa' : destination,",
    "destination,",
)
text = text.replace(
    "departure.isEmpty ? '06:00 AM' : departure,",
    "departure,",
)
text = text.replace(
    "arrival.isEmpty ? '02:30 PM' : arrival,",
    "arrival,",
)
text = text.replace(
    "status.isEmpty ? 'On Schedule' : status,",
    "status,",
)

# Ensure parsed list is typed as List<_DriverTripSchedule>
text = text.replace(
    "final List<_DriverTripSchedule> parsed = listSource",
    "final List<_DriverTripSchedule> parsed = <_DriverTripSchedule>[",
)
text = text.replace(
    "            )\n            .toList();",
    "            ),\n        ];\n        for (final dynamic item in listSource) {\n          if (item is Map) {\n            parsed.add(_DriverTripSchedule.fromMap(item.map((Object? k, Object? v) => MapEntry(k.toString(), v))));\n          }\n        }",
)

path.write_text(text, encoding="utf-8")
print("Fixed driver_dashboard_screen.dart")