import json
from pathlib import Path

arb_files = [
    Path(r"mobile\lib\l10n\app_am.arb"),
    Path(r"mobile\lib\l10n\app_en.arb"),
]

for arb_path in arb_files:
    if not arb_path.exists():
        continue
    data = json.loads(arb_path.read_text(encoding="utf-8"))
    updated = {}
    for k, v in data.items():
        updated[k] = v
        if not k.startswith("@") and not k.startswith("@@"):
            meta_key = f"@{k}"
            if meta_key not in data:
                updated[meta_key] = {"description": f"Localized string for {k}"}
    arb_path.write_text(
        json.dumps(updated, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Updated {arb_path}")
