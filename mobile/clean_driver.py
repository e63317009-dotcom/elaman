from pathlib import Path
f=Path(r"C:\src\SmartTrip Ethiopia\mobile\lib\screens\driver_dashboard_screen.dart")
s=f.read_text(encoding="utf-8-sig")
i=[s.find(k) for k in ("class DriverTaskDetailPage","class _DriverTaskDetailPage") if s.find(k)!=-1]
cut=min(i) if i else len(s)
lt,gt,ar=chr(60),chr(62),chr(61)+chr(62)
lines=[
"class _DriverTaskDetailPage extends StatefulWidget {",
"  const _DriverTaskDetailPage({super.key, required this.taskIndex, required this.title, required this.subtitle, required this.initialTrip, required this.onStatusUpdated});",
"  final int taskIndex; final String title; final String subtitle; final _DriverTripSchedule initialTrip;",
"  final ValueChanged"+lt+"String"+gt+" onStatusUpdated;",
"  @override State"+lt+"_DriverTaskDetailPage"+gt+" createState() "+ar+" _DriverTaskDetailPageState();",
"}",
