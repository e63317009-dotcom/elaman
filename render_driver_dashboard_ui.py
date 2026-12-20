from pathlib import Path
import re

drv_path = Path(r"mobile\lib\screens\driver_dashboard_screen.dart")
if not drv_path.exists():
    print("File not found:", drv_path)
    raise SystemExit(1)

content = drv_path.read_text(encoding="utf-8")

data_block = """const List> kDriverDashboardFeatures = >[
  <String, String>{
    'title': '1. View Assigned Trips – የተመደቡ ጉዞዎችን ማየት',
    'subtitle': 'View Assigned Trips – የተመደቡ ጉዞዎችን ማየት',
  },
  <String, String>{
    'title': '2. View Assigned Bus – የተመደበውን bus መረጃ ማየት',
    'subtitle': 'View Assigned Bus – የተመደበውን bus መረጃ ማየት',
  },
  <String, String>{
    'title': '3. Vehicle Inspection – የbus ሁኔታን መፈተሽ',
    'subtitle': 'Vehicle Inspection – የbus ሁኔታን መፈተሽ',
  },
  <String, String>{
    'title': '4. View Passenger List – የpassenger እና seat information ማየት',
    'subtitle': 'View Passenger List – የpassenger እና seat information ማየት',
  },
  <String, String>{
    'title': '5. Ticket/QR Verification – tickets እና QR codes ማረጋገጥ',
    'subtitle': 'Ticket/QR Verification – tickets እና QR codes ማረጋገጥ',
  },
  <String, String>{
    'title': '6. Manage Boarding – passenger boarding ማስተዳደር',
    'subtitle': 'Manage Boarding – passenger boarding ማስተዳደር',
  },
  <String, String>{
    'title': '7. Start & Manage Trip – trip መጀመር እና status ማዘመን',
    'subtitle': 'Start & Manage Trip – trip መጀመር እና status ማዘመን',
  },
  <String, String>{
    'title': '8. Route & GPS Tracking – route እና bus location መከታተል',
    'subtitle': 'Route & GPS Tracking – route እና bus location መከታተል',
  },
];

const List<String> kAmharaRegionCities = <String>[
  'Bahir Dar – ባሕር ዳር',
  'Gondar – ጎንደር',
  'Dessie – ደሴ',
  'Kombolcha – ኮምቦልቻ',
  'Debre Birhan – ደብረ ብርሃን',
  'Debre Markos – ደብረ ማርቆስ',
  'Debre Tabor – ደብረ ታቦር',
  'Woldiya – ወልድያ',
  'Dabat – ዳባት',
  'Injibara – እንጅባራ',
  'Finote Selam – ፍኖተ ሰላም',
  'Motta – ሞጣ',
  'Dangla – ዳንግላ',
  'Bure – ቡሬ',
  'Chagni – ቻግኒ',
  'Addis Zemen – አዲስ ዘመን',
  'Mekoy – መኮይ',
  'Sekota – ሰቆጣ',
  'Lalibela – ላሊበላ',
  'Nefas Mewcha – ነፋስ መውጫ',
  'Bati – ባቲ',
  'Kobo – ቆቦ',
  'Hayik – ሐይቅ',
  'Mersa – መርሳ',
  'Kemise – ከሚሴ',
  'Shewa Robit – ሸዋ ሮቢት',
  'Debre Sina – ደብረ ሲና',
  'Merawi – መራዊ',
  'Adet – አዴት',
  'Humera – ሁመራ',
];

Widget _buildDriverFeaturesAndCitiesSection(
  BuildContext context, {
  required String? selectedCity,
  required ValueChanged<String?> onCityChanged,
  required ValueChanged<String>? onFeatureSelected,
}) {
  final ThemeData theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Amhara Region Cities – የአማራ ክልል ከተሞች',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: selectedCity != null && kAmharaRegionCities.contains(selectedCity)
                    ? selectedCity
                    : kAmharaRegionCities.first,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Select City / ከተማ ይምረጡ',
                  border: OutlineInputBorder(),
                ),
                items: kAmharaRegionCities
                    .map(
                      (String city) => DropdownMenuItem<String>(
                        value: city,
                        child: Text(city, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(growable: false),
                onChanged: onCityChanged,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'SmartTrip Ethiopia – Driver Dashboard',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              ...kDriverDashboardFeatures.map(
                (Map<String, String> item) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_circle_outline),
                  title: Text(item['title'] ?? ''),
                  subtitle: Text(item['subtitle'] ?? ''),
                  onTap: onFeatureSelected == null
                      ? null
                      : () => onFeatureSelected(item['title'] ?? ''),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}
"""

anchor = "class DriverDashboardScreen"
if "kDriverDashboardFeatures" in content and "_buildDriverFeaturesAndCitiesSection" in content:
    updated = re.sub(
        r"const List> kDriverDashboardFeatures.*?Widget _buildDriverFeaturesAndCitiesSection\(.*?\n\}\n",
        data_block,
        content,
        count=1,
        flags=re.DOTALL,
    )
elif "kDriverDashboardFeatures" in content and "kAmharaRegionCities" in content and anchor in content:
    updated = re.sub(
        r"const List> kDriverDashboardFeatures.*?const List<String> kAmharaRegionCities = <String>\[.*?\];\n",
        data_block,
        content,
        count=1,
        flags=re.DOTALL,
    )
elif anchor in content:
    updated = content.replace(anchor, data_block + "\n" + anchor, 1)
else:
    updated = content + "\n" + data_block

# Also inject the section into the first ListView/Column children list if not already referenced
if "_buildDriverFeaturesAndCitiesSection(" not in updated:
    children_match = re.search(r"children:\s*<Widget>\s*\[", updated)
    if children_match:
        insert_pos = children_match.end()
        inject_widget = """
            _buildDriverFeaturesAndCitiesSection(
              context,
              selectedCity: null,
              onCityChanged: (_) {},
              onFeatureSelected: null,
            ),
            const SizedBox(height: 12),"""
        updated = updated[:insert_pos] + inject_widget + updated[insert_pos:]

drv_path.write_text(updated, encoding="utf-8")
print("Updated driver_dashboard_screen.dart with DropdownButtonFormField for Amhara cities and all 8 driver features.")