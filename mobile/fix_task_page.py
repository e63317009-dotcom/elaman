from pathlib import Path
p=Path(r"lib/screens/driver_dashboard_screen.dart")
s=p.read_text(encoding="utf-8-sig")
i=s.find("class DriverTaskDetailPage")
if i==-1: i=s.find("class _DriverTaskDetailPage")
assert i!=-1
lt,gt,ar=chr(60),chr(62),chr(61)+chr(62)
