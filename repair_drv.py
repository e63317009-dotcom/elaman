from pathlib import Path
import re

p = Path(r"mobile\lib\screens\driver_dashboard_screen.dart")
s = p.read_text(encoding="utf-8-sig")

# Remove previous injected/broken blocks cleanly
s = re.sub(r"(?m)^\s*'[^\r\n']*',?\s*\r?\n?", "", s)
s = re.sub(r"(?m)^\s*\];\s*\r?\n?", "", s)
s = re.sub(r"(?m)^\s*const\s+List[^\r\n]*\r?\n?", "", s)
s = re.sub(r"(?m)^\s*<String,\s*String>\{[^\r\n]*\r?\n?", "", s)
s = re.sub(r"(?m)^Widget\s+_buildDriverFeaturesAndCitiesSection\(BuildContext\s+context\)\s*\{.*?^\}\s*\r?\n?", "", s, flags=re.DOTALL | re.M)
s = re.sub(r"\s*_buildDriverFeaturesAndCitiesSection\(context\),\s*const\s+SizedBox\(height:\s*12\),", "", s)

lt = chr(60)
gt = chr(62)
map_type = f"Map{lt}String, String{gt}"
list_map_type = f"List{lt}{map_type}{gt}"
list_str_type = f"List{lt}String{gt}"
list_widget_type = f"List{lt}Widget{gt}"
dd_type = f"DropdownButtonFormField{lt}String{gt}"
dd_item_type = f"DropdownMenuItem{lt}String{gt}"

helper = (
    f"const {list_map_type} kDriverDashboardFeatures = >[\n"
    f"  <String, String>{{'title': '1. View Assigned Trips – የተመደቡ ጉዞዎችን ማየት', 'subtitle': 'View Assigned Trips – የተመደቡ ጉዞዎችን ማየት'}},\n"
    f"  <String, String>{{'title': '2. View Assigned Bus – የተመደበውን bus መረጃ ማየት', 'subtitle': 'View Assigned Bus – የተመደበውን bus መረጃ ማየት'}},\n"
    f"  <String, String>{{'title': '3. Vehicle Inspection – የbus ሁኔታን መፈተሽ', 'subtitle': 'Vehicle Inspection – የbus ሁኔታን መፈተሽ'}},\n"
    f"  <String, String>{{'title': '4. View Passenger List – የpassenger እና seat information ማየት', 'subtitle': 'View Passenger List – የpassenger እና seat information ማየት'}},\n"
    f"  <String, String>{{'title': '5. Ticket/QR Verification – tickets እና QR codes ማረጋገጥ', 'subtitle': 'Ticket/QR Verification – tickets እና QR codes ማረጋገጥ'}},\n"
    f"  <String, String>{{'title': '6. Manage Boarding – passenger boarding ማስተዳደር', 'subtitle': 'Manage Boarding – passenger boarding ማስተዳደር'}},\n"
    f"  <String, String>{{'title': '7. Start & Manage Trip – trip መጀመር እና status ማዘመን', 'subtitle': 'Start & Manage Trip – trip መጀመር እና status ማዘመን'}},\n"
    f"  <String, String>{{'title': '8. Route & GPS Tracking – route እና bus location መከታተል', 'subtitle': 'Route & GPS Tracking – route እና bus location መከታተል'}},\n"
    f"];\n\n"
    f"const {list_str_type} kAmharaRegionCities = <String>[\n"
    f"  'Bahir Dar – ባሕር ዳር', 'Gondar – ጎንደር', 'Dessie – ደሴ', 'Kombolcha – ኮምቦልቻ',\n"
    f"  'Debre Birhan – ደብረ ብርሃን', 'Debre Markos – ደብረ ማርቆስ', 'Debre Tabor – ደብረ ታቦር', 'Woldiya – ወልድያ',\n"
    f"  'Dabat – ዳባት', 'Injibara – እንጅባራ', 'Finote Selam – ፍኖተ ሰላም', 'Motta – ሞጣ',\n"
    f"  'Dangla – ዳንግላ', 'Bure – ቡሬ', 'Chagni – ቻግኒ', 'Addis Zemen – አዲስ ዘመን',\n"
    f"  'Mekoy – መኮይ', 'Sekota – ሰቆጣ', 'Lalibela – ላሊበላ', 'Nefas Mewcha – ነፋስ መውጫ',\n"
    f"  'Bati – ባቲ', 'Kobo – ቆቦ', 'Hayik – ሐይቅ', 'Mersa – መርሳ',\n"
    f"  'Kemise – ከሚሴ', 'Shewa Robit – ሸዋ ሮቢት', 'Debre Sina – ደብረ ሲና', 'Merawi – መራዊ',\n"
    f"  'Adet – አዴት', 'Humera – ሁመራ',\n"
    f"];\n\n"
    f"Widget _buildDriverFeaturesAndCitiesSection(BuildContext context) {{\n"
    f"  final ThemeData theme = Theme.of(context);\n"
    f"  return Column(\n"
    f"    crossAxisAlignment: CrossAxisAlignment.stretch,\n"
    f"    children: {list_widget_type}[\n"
    f"      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: {list_widget_type}[\n"
    f"        Text('Amhara Region Cities – የአማራ ክልል ከተሞች', style: theme.textTheme.titleMedium),\n"
    f"        const SizedBox(height: 10),\n"
    f"        {dd_type}(\n"
    f"          initialValue: kAmharaRegionCities.first,\n"
    f"          isExpanded: true,\n"
    f"          decoration: const InputDecoration(labelText: 'Select City / ከተማ ይምረጡ', border: OutlineInputBorder()),\n"
    f"          items: kAmharaRegionCities.map((String city) => {dd_item_type}(value: city, child: Text(city, overflow: TextOverflow.ellipsis))).toList(growable: false),\n"
    f"          onChanged: (_) {{}},\n"
    f"        ),\n"
    f"      ]))),\n"
    f"      const SizedBox(height: 12),\n"
    f"      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: {list_widget_type}[\n"
    f"        Text('SmartTrip Ethiopia – Driver Dashboard', style: theme.textTheme.titleMedium),\n"
    f"        const SizedBox(height: 8),\n"
    f"        ...kDriverDashboardFeatures.map(({map_type} item) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const Icon(Icons.check_circle_outline), title: Text(item['title'] ?? ''), subtitle: Text(item['subtitle'] ?? ''))),\n"
    f"      ]))),\n"
    f"    ],\n"
    f"  );\n"
    f"}}\n"
)

m = re.search(r"\bclass\s+DriverDashboardScreen\b", s)
if m:
    s = s[:m.start()] + helper + "\n" + s[m.start():]

m2 = re.search(r"children:\s*(?:<Widget>)?\s*\[", s)
if m2:
    s = s[:m2.end()] + "\n            _buildDriverFeaturesAndCitiesSection(context),\n            const SizedBox(height: 12)," + s[m2.end():]

p.write_text(s, encoding="utf-8")
print("FIXED_DRIVER_ONLY")
