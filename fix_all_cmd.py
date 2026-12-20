from pathlib import Path
import re

# 1. Fix prefer_interpolation_to_compose_strings in payment_flow_screen.dart (if present)
pay_path = Path(r"mobile\lib\screens\payment_flow_screen.dart")
if pay_path.exists():
    pay_text = pay_path.read_text(encoding="utf-8")
    updated_pay = re.sub(
        r"'([^']*)'\s*\+\s*([A-Za-z_][A-Za-z0-9_.]*)",
        r"'\1$\2'",
        pay_text,
    )
    if updated_pay != pay_text:
        pay_path.write_text(updated_pay, encoding="utf-8")
        print("Updated payment_flow_screen.dart string interpolation.")
    else:
        print("No simple '+' string interpolation pattern matched in payment_flow_screen.dart.")

# 2. Deduplicate trips & ensure clean labels in driver_dashboard_screen.dart
drv_path = Path(r"mobile\lib\screens\driver_dashboard_screen.dart")
if drv_path.exists():
    drv_text = drv_path.read_text(encoding="utf-8")
    old_block = """        if (parsed.isNotEmpty && mounted) {
          setState(() {
            _trips = parsed;
            _selectedTripIndex = 0;
          });
        }"""
    new_block = """        if (parsed.isNotEmpty && mounted) {
          final Map<String, _DriverTripSchedule> uniqueByKey =
              <String, _DriverTripSchedule>{};
          for (final _DriverTripSchedule t in parsed) {
            final String key =
                '${t.origin.toLowerCase()}|${t.destination.toLowerCase()}|${t.departureTime.toLowerCase()}|${t.estimatedArrival.toLowerCase()}';
            uniqueByKey.putIfAbsent(key, () => t);
          }
          final List<_DriverTripSchedule> deduped =
              uniqueByKey.values.toList();
          setState(() {
            _trips = deduped.isNotEmpty ? deduped : parsed;
            _selectedTripIndex = 0;
          });
        }"""
    if old_block in drv_text:
        drv_text = drv_text.replace(old_block, new_block, 1)
        drv_path.write_text(drv_text, encoding="utf-8")
        print("Deduplicated trips in driver_dashboard_screen.dart.")
    else:
        print("Trip state block already updated or slightly different.")