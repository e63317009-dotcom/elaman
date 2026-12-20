from pathlib import Path
import re

p = Path(r"mobile\lib\screens\driver_dashboard_screen.dart")
s = p.read_text(encoding="utf-8")

# Fix any broken "const List> ... >[" caused earlier
s = re.sub(r"const List>\s+kDriverDashboardFeatures\s*=\s*>\s*\[", "const List> kDriverDashboardFeatures = >[", s)

# Remove broken/unreferenced block if present before clean re-injection
s = re.sub(r"const List> kDriverDashboardFeatures\s*=\s*>\[.*?\n\};\s*", "", s, flags=re.DOTALL)
s = re.sub(r"const List<String> kAmharaRegionCities\s*=\s*<String>\[.*?\n\};\s*", "", s, flags=re.DOTALL)
s = re.sub(r"Widget _buildDriverFeaturesAndCitiesSection\(BuildContext context\)\s*\{.*?\n\}\s*", "", s, flags=re.DOTALL)
s = re.sub(r"\s*_buildDriverFeaturesAndCitiesSection\(context\),\s*const SizedBox\(height: 12\),\s*", "\n", s)

lt = chr(60)
gt = chr(62)

helper_block = f"""const List{lt}Map{lt}String, String{gt}{gt} kDriverDashboardFeatures = {lt}Map{lt}String, String{gt}{gt}[
  {lt}String, String{gt}{{'title': '1. View Assigned Trips – የተመደቡ ጉዞዎችን ማየት', 'subtitle': 'View Assigned Trips – የተመደቡ ጉዞዎችን ማየት'}},
  {lt}String, String{gt}{{'title': '2. View Assigned Bus – የተመደበውን bus መረጃ ማየት', 'subtitle': 'View Assigned Bus – የተመደበውን bus መረጃ ማየት'}},
  {lt}String, String{gt}{{'title': '3. Vehicle Inspection – የbus ሁኔታን መፈተሽ', 'subtitle': 'Vehicle Inspection – የbus ሁኔታን መፈተሽ'}},
  {lt}String, String{gt}{{'title': '4. View Passenger List – የpassenger እና seat information ማየት', 'subtitle': 'View Passenger List – የpassenger እና seat information ማየት'}},
  {lt}String, String{gt}{{'title': '5. Ticket/QR Verification – tickets እና QR codes ማረጋገጥ', 'subtitle': 'Ticket/QR Verification – tickets እና QR codes ማረጋገጥ'}},
  {lt}String, String{gt}{{'title': '6. Manage Boarding – passenger boarding ማስተዳደር', 'subtitle': 'Manage Boarding – passenger boarding ማስተዳደር'}},
  {lt}String, String{gt}{{'title': '7. Start & Manage Trip – trip መጀመር እና status ማዘመን', 'subtitle': 'Start & Manage Trip – trip መጀመር እና status ማዘመን'}},
  {lt}String, String{gt}{{'title': '8. Route & GPS Tracking – route እና bus location መከታተል', 'subtitle': 'Route & GPS Tracking – route እና bus location መከታተል'}},
];

const List{lt}String{gt} kAmharaRegionCities = {lt}String{gt}[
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

Widget _buildDriverFeaturesAndCitiesSection(BuildContext context) {
  final ThemeData theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: {lt}Widget{gt}[
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: {lt}Widget{gt}[
              Text('Amhara Region Cities – የአማራ ክልል ከተሞች', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              DropdownButtonFormField{lt}String{gt}(
                initialValue: kAmharaRegionCities.first,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Select City / ከተማ ይምረጡ',
                  border: OutlineInputBorder(),
                ),
                items: kAmharaRegionCities
                    .map((String city) => DropdownMenuItem{lt}String{gt}(
                          value: city,
                          child: Text(city, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(growable: false),
                onChanged: (_) {},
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
            children: {lt}Widget{gt}[
              Text('SmartTrip Ethiopia – Driver Dashboard', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              ...kDriverDashboardFeatures.map((Map{lt}String, String{gt} item) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.check_circle_outline),
                    title: Text(item['title'] ?? ''),
                    subtitle: Text(item['subtitle'] ?? ''),
                  )),
            ],
          ),
        ),
      ),
    ],
  );
}
"""

m_cls = re.search(r"\bclass\s+DriverDashboardScreen\b", s)
if m_cls:
    s = s[:m_cls.start()] + helper_block + "\n" + s[m_cls.start():]

m_ch = re.search(r"children:\s*(?:<Widget>)?\s*\[", s)
if m_ch:
    s = s[:m_ch.end()] + "\n            _buildDriverFeaturesAndCitiesSection(context),\n            const SizedBox(height: 12)," + s[m_ch.end():]

p.write_text(s, encoding="utf-8")
print("FIXED_DRIVER_UI")