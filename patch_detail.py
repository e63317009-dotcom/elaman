from pathlib import Path
lt, gt, ar = chr(60), chr(62), chr(61)+chr(62)
p = Path(r"lib/screens/driver_dashboard_screen.dart")
s = p.read_text(encoding="utf-8-sig")
i = max(s.rfind("class DriverTaskDetailPage"), s.rfind("class _DriverTaskDetailPage"))
assert i != -1, "CLASS_NOT_FOUND"
