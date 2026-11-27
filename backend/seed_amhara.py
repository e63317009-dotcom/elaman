from datetime import datetime, timedelta, timezone
from uuid import uuid5, NAMESPACE_DNS
from sqlalchemy import select
from app.database import SessionLocal
from app.models import Stop, Route, TransportCompany, Vehicle, Trip

coords = {
    "Dangila": (36.84, 11.25), "Chagni": (36.50, 10.95), "Gimjabet": (36.93, 10.97),
    "Addis Kidam": (36.83, 10.93), "Finote Selam": (37.27, 10.70), "Bure": (37.07, 10.70),
    "Adet": (37.49, 10.67), "Merawi": (37.16, 11.41), "Bichena": (38.20, 10.45),
    "Mota": (37.87, 11.08), "Dejen": (38.14, 10.17), "Lumame": (38.11, 10.64),
    "Debre Tabor": (38.02, 11.85), "Nefas Mewcha": (38.47, 11.73), "Addis Zemen": (37.78, 12.12),
    "Wereta": (37.70, 11.92), "Metemma": (36.15, 12.96), "Debark": (37.90, 13.13),
    "Azezo": (37.44, 12.54), "Woldia": (39.60, 11.83), "Lalibela": (39.04, 12.03),
    "Kobo": (39.63, 12.14), "Mersa": (39.66, 11.67), "Dessie": (39.63, 11.13),
    "Kombolcha": (39.74, 11.08), "Hayq": (39.68, 11.31), "Wuchale": (39.61, 11.51),
    "Sekota": (39.03, 12.63), "Kemise": (39.87, 10.72), "Bati": (40.02, 11.19),
    "Debre Berhan": (39.53, 9.68), "Ataye": (39.93, 10.35), "Shewa Robit": (39.90, 10.00),
}

specs = [
    ("Injibara", "Dangila", 55, 60, 120.0),
    ("Dangila", "Bahir Dar", 80, 85, 180.0),
    ("Bahir Dar", "Gondar", 180, 210, 450.0),
    ("Bahir Dar", "Debre Markos", 300, 340, 680.0),
    ("Debre Markos", "Dejen", 115, 130, 280.0),
    ("Dejen", "Debre Berhan", 185, 205, 420.0),
    ("Debre Berhan", "Addis Ababa", 130, 150, 260.0),
    ("Bahir Dar", "Debre Tabor", 105, 130, 250.0),
    ("Debre Tabor", "Woldia", 185, 230, 430.0),
    ("Woldia", "Lalibela", 120, 165, 320.0),
    ("Woldia", "Dessie", 180, 210, 400.0),
    ("Dessie", "Kombolcha", 25, 35, 80.0),
    ("Kombolcha", "Kemise", 70, 85, 160.0),
    ("Gondar", "Debark", 100, 130, 240.0),
]

db = SessionLocal()
now = datetime.now(timezone.utc).replace(tzinfo=None)
existing_trip = db.scalars(select(Trip)).first()
st = getattr(existing_trip.status, "value", existing_trip.status) if existing_trip else "scheduled"
company = db.scalars(select(TransportCompany)).first()
vehicle = db.scalars(select(Vehicle)).first()

for city, (lon, lat) in coords.items():
    sid = uuid5(NAMESPACE_DNS, f"smarttrip.stop.{city.lower()}")
    if not db.get(Stop, sid):
        db.add(Stop(id=sid, stop_name=f"{city} Bus Station", city=city, region="Amhara", location=f"SRID=4326;POINT({lon} {lat})", is_active=True, created_at=now, updated_at=now))
db.flush()

stops = {s.city: s for s in db.scalars(select(Stop)).all() if s.city}
base_dt = now + timedelta(days=1, hours=6)
refreshed = 0
created = 0

for idx, (o, d, km, mins, fare) in enumerate(specs):
    if o not in stops or d not in stops or not company or not vehicle:
        continue
    rid = uuid5(NAMESPACE_DNS, f"smarttrip.route.{o.lower()}.{d.lower()}")
    if not db.get(Route, rid):
        db.add(Route(id=rid, company_id=company.id, route_name=f"{o} - {d}", origin_stop_id=stops[o].id, destination_stop_id=stops[d].id, distance_km=km, estimated_duration_minutes=mins, is_active=True, created_at=now, updated_at=now))
    db.flush()
    tid = uuid5(NAMESPACE_DNS, f"smarttrip.trip.{o.lower()}.{d.lower()}")
    dep_at = base_dt + timedelta(hours=idx)
    arr_at = dep_at + timedelta(minutes=mins)
    trip_obj = db.get(Trip, tid)
    if not trip_obj:
        db.add(Trip(id=tid, route_id=rid, vehicle_id=vehicle.id, departure_stop_id=stops[o].id, arrival_stop_id=stops[d].id, departure_at=dep_at, scheduled_arrival_at=arr_at, fare=fare, currency="ETB", status="scheduled", available_seats=vehicle.seat_capacity or 45, notes=f"Amhara intercity route {o} to {d}", created_at=now, updated_at=now))
        created += 1
    else:
        cur_status = getattr(trip_obj.status, "value", trip_obj.status)
        if cur_status in {"scheduled", "boarding"}:
            trip_obj.departure_at = dep_at
            trip_obj.scheduled_arrival_at = arr_at
            trip_obj.updated_at = now
            refreshed += 1

db.commit()
print(f"STOPS: {db.query(Stop).count()} ROUTES: {db.query(Route).count()} TRIPS: {db.query(Trip).count()} CREATED: {created} REFRESHED: {refreshed}")
