from pathlib import Path
lt,gt,ar=chr(60),chr(62),chr(61)+chr(62)
f=Path(r"C:\src\SmartTrip Ethiopia\mobile\lib\screens\driver_dashboard_screen.dart")
s=f.read_text(encoding="utf-8-sig")
i=[s.find(k) for k in ("class DriverTaskDetailPage","class _DriverTaskDetailPage") if s.find(k)!=-1]
cut=min(i)
h="\nclass _DriverTaskDetailPage extends StatefulWidget {\n  const _DriverTaskDetailPage({super.key,required this.taskIndex,required this.title,required this.subtitle,required this.initialTrip,required this.onStatusUpdated});\n  final int taskIndex; final String title; final String subtitle; final _DriverTripSchedule initialTrip; final ValueChanged<String> onStatusUpdated;\n  @override State<_DriverTaskDetailPage> createState() => _DriverTaskDetailPageState();\n}\nclass _DriverTaskDetailPageState extends State<_DriverTaskDetailPage> {\n  late String _status=widget.initialTrip.status; int _ci=0;\n  final Map<String,bool> _chk={\x27Brakes\x27:true,\x27Tires\x27:true,\x27Lights\x27:true,\x27Fuel\x27:true,\x27Documents\x27:true};\n  final List<Map<String,Object>> _pax=[{\x27name\x27:\x27Abebe Kebede\x27,\x27seat\x27:\x2704\x27,\x27in\x27:true},{\x27name\x27:\x27Selamawit Tadesse\x27,\x27seat\x27:\x2712\x27,\x27in\x27:false},{\x27name\x27:\x27Dawit Alemu\x27,\x27seat\x27:\x2719\x27,\x27in\x27:true}];\n"
