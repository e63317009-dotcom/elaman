"""
SmartTrip Ethiopia — Trip API
==============================

Responsibilities:
- Search trips by origin/destination stops, cities, routes, operators,
  departure window, status, and fare.
- Filter trips by departure time, status, and fare.
- Paginate trip search results with human-readable route, stop,
  operator, and vehicle metadata.
- Retrieve trip details by identifier.
- Update trip departure_at (and keep scheduled_arrival_at valid) to a future timestamp.
- Provide transport information for the Flutter application.

Architecture:
    Flutter / Dart
        -> FastAPI trip router
        -> SQLAlchemy ORM
        -> PostgreSQL
"""

from __future__ import annotations

import logging
from datetime import date, datetime, time, timedelta, timezone
from decimal import Decimal
from enum import Enum
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import String, cast, func, inspect as sa_inspect, or_, select, text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import CurrentDriver
from app.models import Route, Stop, TransportCompany, Trip, TripSeat, Vehicle

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/trips",
    tags=["Trips"],
    responses={
        400: {"description": "Invalid request"},
        404: {"description": "Trip not found"},
        422: {"description": "Validation error"},
        503: {"description": "Trip service temporarily unavailable"},
    },
)

DEFAULT_PAGE_SIZE = 20
MAX_PAGE_SIZE = 100
MAX_SEARCH_LENGTH = 120

SENSITIVE_FIELDS = {
    "password",
    "password_hash",
    "hashed_password",
    "secret",
    "secret_key",
    "access_token",
    "refresh_token",
    "token_hash",
    "private_key",
    "api_secret",
}

SPATIAL_FIELDS = {
    "location",
    "coordinates",
    "geography",
    "geometry",
    "geom",
    "point",
}


class TripDepartureUpdate(BaseModel):
    """Payload for updating a trip's departure_at timestamp to a future time."""

    departure_at: datetime = Field(
        ...,
        description=(
            "New future departure timestamp in ISO-8601 format "
            "(timezone-aware recommended; naive datetimes are treated as UTC)."
        ),
    )


# ===========================================================================
# Shared helpers
# ===========================================================================

def _model_column(model: type, *names: str) -> Any | None:
    """Return the first mapped column matching one of the supplied names."""
    mapper = sa_inspect(model)

    for name in names:
        if name in mapper.column_attrs:
            return getattr(model, name)

    return None


def _required_column(model: type, *names: str) -> Any:
    column = _model_column(model, *names)

    if column is None:
        logger.error(
            "Expected mapped column missing from %s: %s",
            model.__name__,
            ", ".join(names),
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="The trip service configuration is incomplete.",
        )

    return column


def _to_utc(dt: datetime) -> datetime:
    """Normalize a datetime to timezone-aware UTC."""
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def _format_for_column(dt_utc: datetime, column: Any) -> datetime:
    """Match column timezone awareness (aware vs naive)."""
    col_type = getattr(column.property.columns[0], "type", None)
    is_tz_aware = bool(getattr(col_type, "timezone", True))
    return dt_utc if is_tz_aware else dt_utc.replace(tzinfo=None)


def _validate_future_departure(departure_at: datetime) -> datetime:
    """Ensure departure_at is strictly in the future relative to current UTC time."""
    departure_utc = _to_utc(departure_at)
    now_utc = datetime.now(timezone.utc)

    if departure_utc <= now_utc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail={
                "code": "departure_must_be_in_future",
                "message": "departure_at must be set to a future timestamp.",
                "departure_at": departure_utc.isoformat(),
                "now_utc": now_utc.isoformat(),
            },
        )

    return departure_utc


def _compute_updated_arrival_utc(
    trip: Trip,
    old_departure_raw: Any,
    new_departure_utc: datetime,
    db: Session,
) -> datetime:
    """Keep scheduled_arrival_at strictly after new_departure_utc."""
    duration: timedelta | None = None

    old_arrival_raw = getattr(trip, "scheduled_arrival_at", None)
    if isinstance(old_departure_raw, datetime) and isinstance(old_arrival_raw, datetime):
        delta = _to_utc(old_arrival_raw) - _to_utc(old_departure_raw)
        if delta > timedelta(0):
            duration = delta

    if duration is None:
        route_id = getattr(trip, "route_id", None)
        if route_id is not None:
            route = db.scalar(select(Route).where(Route.id == route_id))
            est_mins = getattr(route, "estimated_duration_minutes", None)
            if isinstance(est_mins, (int, float)) and est_mins > 0:
                duration = timedelta(minutes=float(est_mins))

    if duration is None or duration <= timedelta(0):
        duration = timedelta(hours=3)

    return new_departure_utc + duration


def _json_value(value: Any) -> Any:
    """Convert common Python values into JSON-compatible values."""
    if isinstance(value, Enum):
        return value.value

    if isinstance(value, (datetime, date, time)):
        return value.isoformat()

    if isinstance(value, (UUID, Decimal)):
        return str(value)

    if isinstance(value, dict):
        return {
            str(key): _json_value(item)
            for key, item in value.items()
        }

    if isinstance(value, (list, tuple)):
        return [_json_value(item) for item in value]

    if isinstance(value, (str, int, float, bool)) or value is None:
        return value

    return str(value)


def _clean_text(value: Any) -> str | None:
    if value is None:
        return None
    if isinstance(value, Enum):
        value = value.value
    text_val = str(value).strip()
    return text_val if text_val else None


def _format_stop_label(stop: Stop | None, fallback: str) -> str:
    """Build a human-readable city/stop label for Ethiopian intercity routes."""
    if stop is None:
        return fallback

    city = _clean_text(getattr(stop, "city", None))
    stop_name = _clean_text(getattr(stop, "stop_name", None))

    if city and stop_name:
        if city.lower() in stop_name.lower():
            return stop_name
        return f"{city} ({stop_name})"

    return city or stop_name or fallback


def _format_vehicle_label(vehicle: Vehicle | None) -> str:
    """Build a readable vehicle/bus class label."""
    if vehicle is None:
        return "Intercity Bus"

    make = _clean_text(getattr(vehicle, "make", None))
    model = _clean_text(getattr(vehicle, "model", None))
    vehicle_type = _clean_text(getattr(vehicle, "vehicle_type", None))

    parts = [p for p in (make, model) if p]
    if parts:
        return " ".join(parts)

    if vehicle_type:
        return vehicle_type.replace("_", " ").title()

    return "Intercity Bus"


def _build_lookup_maps(
    db: Session,
    trips: list[Trip],
) -> tuple[
    dict[Any, Stop],
    dict[Any, Route],
    dict[Any, TransportCompany],
    dict[Any, Vehicle],
]:
    """Batch-load Stops, Routes, TransportCompanies, and Vehicles without N+1 queries."""
    stop_ids = {
        val
        for t in trips
        for val in (
            getattr(t, "departure_stop_id", None),
            getattr(t, "arrival_stop_id", None),
        )
        if val is not None
    }
    route_ids = {
        getattr(t, "route_id", None)
        for t in trips
        if getattr(t, "route_id", None) is not None
    }
    vehicle_ids = {
        getattr(t, "vehicle_id", None)
        for t in trips
        if getattr(t, "vehicle_id", None) is not None
    }

    stops_by_id: dict[Any, Stop] = {}
    if stop_ids:
        stops = list(db.scalars(select(Stop).where(Stop.id.in_(stop_ids))).all())
        stops_by_id = {s.id: s for s in stops}

    routes_by_id: dict[Any, Route] = {}
    if route_ids:
        routes = list(db.scalars(select(Route).where(Route.id.in_(route_ids))).all())
        routes_by_id = {r.id: r for r in routes}

    vehicles_by_id: dict[Any, Vehicle] = {}
    if vehicle_ids:
        vehicles = list(
            db.scalars(select(Vehicle).where(Vehicle.id.in_(vehicle_ids))).all()
        )
        vehicles_by_id = {v.id: v for v in vehicles}

    company_ids = {
        cid
        for cid in (
            *(getattr(r, "company_id", None) for r in routes_by_id.values()),
            *(getattr(v, "company_id", None) for v in vehicles_by_id.values()),
        )
        if cid is not None
    }

    companies_by_id: dict[Any, TransportCompany] = {}
    if company_ids:
        companies = list(
            db.scalars(
                select(TransportCompany).where(TransportCompany.id.in_(company_ids))
            ).all()
        )
        companies_by_id = {c.id: c for c in companies}

    return stops_by_id, routes_by_id, companies_by_id, vehicles_by_id


def _serialize_trip(
    trip: Trip,
    db: Session | None = None,
    *,
    stops_by_id: dict[Any, Stop] | None = None,
    routes_by_id: dict[Any, Route] | None = None,
    companies_by_id: dict[Any, TransportCompany] | None = None,
    vehicles_by_id: dict[Any, Vehicle] | None = None,
) -> dict[str, Any]:
    """
    Serialize mapped Trip columns plus human-readable origin/destination,
    route, transport company, and vehicle labels.
    """
    mapper = sa_inspect(type(trip))
    result: dict[str, Any] = {}

    for attribute in mapper.column_attrs:
        name = attribute.key
        normalized = name.lower()

        if normalized in SENSITIVE_FIELDS:
            continue

        if normalized in SPATIAL_FIELDS:
            continue

        result[name] = _json_value(getattr(trip, name))

    session = db if db is not None else sa_inspect(trip).session
    if (
        stops_by_id is None
        or routes_by_id is None
        or companies_by_id is None
        or vehicles_by_id is None
    ) and session is not None:
        stops_by_id, routes_by_id, companies_by_id, vehicles_by_id = (
            _build_lookup_maps(session, [trip])
        )

    stops_map = stops_by_id or {}
    routes_map = routes_by_id or {}
    companies_map = companies_by_id or {}
    vehicles_map = vehicles_by_id or {}

    dep_stop = stops_map.get(getattr(trip, "departure_stop_id", None))
    arr_stop = stops_map.get(getattr(trip, "arrival_stop_id", None))
    route = routes_map.get(getattr(trip, "route_id", None))
    vehicle = vehicles_map.get(getattr(trip, "vehicle_id", None))

    company_id = getattr(route, "company_id", None) or getattr(
        vehicle, "company_id", None
    )
    company = companies_map.get(company_id)

    origin_city = _clean_text(getattr(dep_stop, "city", None))
    destination_city = _clean_text(getattr(arr_stop, "city", None))
    departure_stop_name = _clean_text(getattr(dep_stop, "stop_name", None))
    arrival_stop_name = _clean_text(getattr(arr_stop, "stop_name", None))

    origin_name = _format_stop_label(dep_stop, "Departure")
    destination_name = _format_stop_label(arr_stop, "Destination")

    route_name = (
        _clean_text(getattr(route, "route_name", None))
        or f"{origin_name} -> {destination_name}"
    )

    company_name = (
        _clean_text(getattr(company, "company_name", None))
        or "SmartTrip Partner"
    )

    vehicle_label = _format_vehicle_label(vehicle)
    vehicle_type = _clean_text(getattr(vehicle, "vehicle_type", None))
    registration_plate = _clean_text(getattr(vehicle, "registration_plate", None))
    fleet_number = _clean_text(getattr(vehicle, "fleet_number", None))

    result.update(
        {
            "origin_name": origin_name,
            "destination_name": destination_name,
            "origin_city": origin_city,
            "destination_city": destination_city,
            "departure_stop_name": departure_stop_name,
            "arrival_stop_name": arrival_stop_name,
            "route_name": route_name,
            "estimated_duration_minutes": getattr(
                route, "estimated_duration_minutes", None
            ),
            "distance_km": _json_value(getattr(route, "distance_km", None)),
            "company_name": company_name,
            "operator_name": company_name,
            "vehicle_name": vehicle_label,
            "vehicle_label": vehicle_label,
            "vehicle_type": vehicle_type,
            "registration_plate": registration_plate,
            "fleet_number": fleet_number,
        }
    )

    return result


def _serialize_page(
    items: list[Trip],
    *,
    page: int,
    page_size: int,
    total: int,
    db: Session | None = None,
) -> dict[str, Any]:
    """Return a consistent paginated response with human-readable trip fields."""
    session = db
    if session is None and items:
        session = sa_inspect(items[0]).session

    stops_by_id: dict[Any, Stop] = {}
    routes_by_id: dict[Any, Route] = {}
    companies_by_id: dict[Any, TransportCompany] = {}
    vehicles_by_id: dict[Any, Vehicle] = {}

    if session is not None and items:
        stops_by_id, routes_by_id, companies_by_id, vehicles_by_id = (
            _build_lookup_maps(session, items)
        )

    return {
        "items": [
            _serialize_trip(
                item,
                session,
                stops_by_id=stops_by_id,
                routes_by_id=routes_by_id,
                companies_by_id=companies_by_id,
                vehicles_by_id=vehicles_by_id,
            )
            for item in items
        ],
        "pagination": {
            "page": page,
            "page_size": page_size,
            "total": total,
            "pages": (total + page_size - 1) // page_size,
        },
    }


def _coerce_identifier(raw_id: str, column: Any) -> Any:
    """Convert an identifier using the mapped SQLAlchemy column type."""
    try:
        python_type = column.property.columns[0].type.python_type
    except (AttributeError, NotImplementedError, IndexError):
        return raw_id

    try:
        if python_type is UUID:
            return UUID(raw_id)

        if python_type is int:
            return int(raw_id)

        if python_type is str:
            return raw_id

        return raw_id

    except (ValueError, TypeError, OverflowError):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="The supplied identifier has an invalid format.",
        ) from None


def _normalize_status(value: str) -> str:
    normalized = value.strip().lower()

    allowed = {
        "scheduled",
        "boarding",
        "departed",
        "completed",
        "cancelled",
        "delayed",
    }

    if normalized not in allowed:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Unsupported trip status filter.",
        )

    return normalized


def _check_departure_window(
    departure_from: datetime | None,
    departure_to: datetime | None,
) -> None:
    if (
        departure_from is not None
        and departure_to is not None
        and departure_from > departure_to
    ):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="departure_from must not be later than departure_to.",
        )


def _apply_search_filters(
    statement: Any,
    *,
    origin_stop_id: str | None,
    destination_stop_id: str | None,
    departure_from: datetime | None,
    departure_to: datetime | None,
    trip_status: str | None,
    min_fare: Decimal | None,
    max_fare: Decimal | None,
    currency: str | None,
    search: str | None,
) -> Any:
    """Apply optional filters using Trip columns and readable route/stop/company/vehicle text."""

    departure_column = _model_column(Trip, "departure_at")
    origin_column = _model_column(Trip, "departure_stop_id")
    destination_column = _model_column(Trip, "arrival_stop_id")
    status_column = _model_column(Trip, "status")
    fare_column = _model_column(Trip, "fare")
    currency_column = _model_column(Trip, "currency")

    if origin_stop_id is not None:
        if origin_column is None:
            raise HTTPException(
                status_code=500,
                detail="Trip origin filtering is not configured.",
            )

        statement = statement.where(
            origin_column == _coerce_identifier(
                origin_stop_id,
                origin_column,
            )
        )

    if destination_stop_id is not None:
        if destination_column is None:
            raise HTTPException(
                status_code=500,
                detail="Trip destination filtering is not configured.",
            )

        statement = statement.where(
            destination_column == _coerce_identifier(
                destination_stop_id,
                destination_column,
            )
        )

    if departure_from is not None:
        if departure_column is None:
            raise HTTPException(
                status_code=500,
                detail="Trip departure-time filtering is not configured.",
            )

        statement = statement.where(
            departure_column >= departure_from
        )

    if departure_to is not None:
        if departure_column is None:
            raise HTTPException(
                status_code=500,
                detail="Trip departure-time filtering is not configured.",
            )

        statement = statement.where(
            departure_column <= departure_to
        )

    if trip_status is not None:
        if status_column is None:
            raise HTTPException(
                status_code=500,
                detail="Trip status filtering is not configured.",
            )

        statement = statement.where(
            func.lower(cast(status_column, String))
            == _normalize_status(trip_status)
        )

    if min_fare is not None or max_fare is not None:
        if fare_column is None:
            raise HTTPException(
                status_code=500,
                detail="Trip fare filtering is not configured.",
            )

        if min_fare is not None:
            statement = statement.where(fare_column >= min_fare)

        if max_fare is not None:
            statement = statement.where(fare_column <= max_fare)

    if currency is not None:
        if currency_column is None:
            raise HTTPException(
                status_code=500,
                detail="Trip currency filtering is not configured.",
            )

        statement = statement.where(
            func.upper(currency_column) == currency.upper()
        )

    if search:
        search_value = search.strip()

        if search_value:
            pattern = f"%{search_value}%"

            matching_stop_ids = select(Stop.id).where(
                or_(
                    Stop.city.ilike(pattern),
                    Stop.stop_name.ilike(pattern),
                    Stop.region.ilike(pattern),
                )
            )
            matching_company_ids = select(TransportCompany.id).where(
                TransportCompany.company_name.ilike(pattern)
            )
            matching_route_ids = select(Route.id).where(
                or_(
                    Route.route_name.ilike(pattern),
                    Route.origin_stop_id.in_(matching_stop_ids),
                    Route.destination_stop_id.in_(matching_stop_ids),
                    Route.company_id.in_(matching_company_ids),
                )
            )
            matching_vehicle_ids = select(Vehicle.id).where(
                or_(
                    Vehicle.make.ilike(pattern),
                    Vehicle.model.ilike(pattern),
                    Vehicle.registration_plate.ilike(pattern),
                    Vehicle.company_id.in_(matching_company_ids),
                )
            )

            searchable_conditions = []
            if origin_column is not None:
                searchable_conditions.append(origin_column.in_(matching_stop_ids))
            if destination_column is not None:
                searchable_conditions.append(destination_column.in_(matching_stop_ids))

            route_column = _model_column(Trip, "route_id")
            if route_column is not None:
                searchable_conditions.append(route_column.in_(matching_route_ids))

            vehicle_column = _model_column(Trip, "vehicle_id")
            if vehicle_column is not None:
                searchable_conditions.append(vehicle_column.in_(matching_vehicle_ids))

            status_col = _model_column(Trip, "status")
            if status_col is not None:
                searchable_conditions.append(
                    cast(status_col, String).ilike(pattern)
                )

            if searchable_conditions:
                statement = statement.where(or_(*searchable_conditions))

    return statement


def _database_error(operation: str) -> HTTPException:
    logger.exception("Database error in trip operation: %s", operation)

    return HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail="Trip information is temporarily unavailable.",
    )


# ===========================================================================
# Search trips
# ===========================================================================

@router.get(
    "/search",
    summary="Search scheduled trips",
    description=(
        "Search trips by stops, cities, routes, operators, departure window, "
        "status, fare, and currency."
    ),
)
def search_trips(
    origin_stop_id: str | None = Query(None),
    destination_stop_id: str | None = Query(None),
    departure_from: datetime | None = Query(
        None,
        description="Earliest departure datetime, including timezone when known.",
    ),
    departure_to: datetime | None = Query(
        None,
        description="Latest departure datetime, including timezone when known.",
    ),
    trip_status: str | None = Query(None, alias="status"),
    min_fare: Decimal | None = Query(None, ge=0),
    max_fare: Decimal | None = Query(None, ge=0),
    currency: str | None = Query(None, min_length=3, max_length=3),
    search: str | None = Query(None, max_length=MAX_SEARCH_LENGTH),
    page: int = Query(1, ge=1),
    page_size: int = Query(
        DEFAULT_PAGE_SIZE,
        ge=1,
        le=MAX_PAGE_SIZE,
    ),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Search trips and return paginated results."""
    _check_departure_window(departure_from, departure_to)

    if min_fare is not None and max_fare is not None:
        if min_fare > max_fare:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="min_fare must not exceed max_fare.",
            )

    if origin_stop_id and destination_stop_id:
        origin_column = _required_column(Trip, "departure_stop_id")
        destination_column = _required_column(Trip, "arrival_stop_id")

        origin_id = _coerce_identifier(
            origin_stop_id,
            origin_column,
        )
        destination_id = _coerce_identifier(
            destination_stop_id,
            destination_column,
        )

        if (
            type(origin_id) is type(destination_id)
            and origin_id == destination_id
        ):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="Origin and destination must be different stops.",
            )

    departure_column = _required_column(Trip, "departure_at")
    primary_key = _required_column(Trip, "id")

    try:
        statement = select(Trip)

        statement = _apply_search_filters(
            statement,
            origin_stop_id=origin_stop_id,
            destination_stop_id=destination_stop_id,
            departure_from=departure_from,
            departure_to=departure_to,
            trip_status=trip_status,
            min_fare=min_fare,
            max_fare=max_fare,
            currency=currency,
            search=search,
        )

        count_statement = select(func.count()).select_from(
            statement.order_by(None).subquery()
        )
        total = db.scalar(count_statement) or 0

        offset = (page - 1) * page_size

        items = list(
            db.scalars(
                statement
                .order_by(departure_column.asc(), primary_key.asc())
                .offset(offset)
                .limit(page_size)
            ).all()
        )

        return _serialize_page(
            items,
            page=page,
            page_size=page_size,
            total=total,
            db=db,
        )

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to search trips")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Trip search is temporarily unavailable.",
        ) from None


# ===========================================================================
# Driver's assigned trips
# ===========================================================================

@router.get(
    "/driver/me",
    summary="List authenticated driver's assigned trips",
    description=(
        "Return only trips assigned to the authenticated driver, "
        "with pagination and optional status/departure filters."
    ),
)
def list_driver_trips(
    current_driver: CurrentDriver,
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    trip_status: str | None = Query(None, alias="status"),
    departure_from: datetime | None = Query(None),
    departure_to: datetime | None = Query(None),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return trips assigned to the authenticated driver only."""
    _check_departure_window(departure_from, departure_to)

    departure_column = _required_column(Trip, "departure_at")
    primary_key = _required_column(Trip, "id")
    driver_column = _required_column(Trip, "driver_id")
    status_column = _model_column(Trip, "status")

    try:
        statement = select(Trip).where(
            driver_column == current_driver.id
        )

        if trip_status is not None:
            if status_column is None:
                raise HTTPException(
                    status_code=500,
                    detail="Trip status filtering is not configured.",
                )
            statement = statement.where(
                func.lower(cast(status_column, String))
                == _normalize_status(trip_status)
            )

        if departure_from is not None:
            statement = statement.where(
                departure_column >= departure_from
            )

        if departure_to is not None:
            statement = statement.where(
                departure_column <= departure_to
            )

        total = (
            db.scalar(
                select(func.count()).select_from(
                    statement.order_by(None).subquery()
                )
            )
            or 0
        )

        items = list(
            db.scalars(
                statement
                .order_by(departure_column.asc(), primary_key.asc())
                .offset((page - 1) * page_size)
                .limit(page_size)
            ).all()
        )

        return _serialize_page(
            items,
            page=page,
            page_size=page_size,
            total=total,
            db=db,
        )

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception(
            "Failed to list assigned trips for authenticated driver"
        )
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Assigned trips are temporarily unavailable.",
        ) from None


# ===========================================================================
# List trips
# ===========================================================================

@router.get(
    "",
    summary="List trips",
    description="Return paginated trips ordered by departure time.",
)
def list_trips(
    page: int = Query(1, ge=1),
    page_size: int = Query(
        DEFAULT_PAGE_SIZE,
        ge=1,
        le=MAX_PAGE_SIZE,
    ),
    trip_status: str | None = Query(None, alias="status"),
    departure_from: datetime | None = Query(None),
    departure_to: datetime | None = Query(None),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """List trips with optional status and departure-time filters."""
    _check_departure_window(departure_from, departure_to)

    departure_column = _required_column(Trip, "departure_at")
    primary_key = _required_column(Trip, "id")
    status_column = _model_column(Trip, "status")

    try:
        statement = select(Trip)

        if trip_status is not None:
            if status_column is None:
                raise HTTPException(
                    status_code=500,
                    detail="Trip status filtering is not configured.",
                )

            statement = statement.where(
                func.lower(cast(status_column, String))
                == _normalize_status(trip_status)
            )

        if departure_from is not None:
            statement = statement.where(
                departure_column >= departure_from
            )

        if departure_to is not None:
            statement = statement.where(
                departure_column <= departure_to
            )

        total = (
            db.scalar(
                select(func.count()).select_from(
                    statement.order_by(None).subquery()
                )
            )
            or 0
        )

        items = list(
            db.scalars(
                statement
                .order_by(departure_column.asc(), primary_key.asc())
                .offset((page - 1) * page_size)
                .limit(page_size)
            ).all()
        )

        return _serialize_page(
            items,
            page=page,
            page_size=page_size,
            total=total,
            db=db,
        )

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to list trips")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Trips are temporarily unavailable.",
        ) from None


# ===========================================================================
# Trip seat availability
# ===========================================================================

@router.get(
    "/{trip_id}/seats",
    summary="List seats for a trip",
    description=(
        "Return the actual seats belonging to a trip, including "
        "seat identifiers, labels, statuses, classes, and extra fares."
    ),
)
def list_trip_seats(
    trip_id: str,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return read-only seat availability for one existing trip."""

    trip_id_column = _required_column(Trip, "id")
    seat_trip_id_column = _required_column(TripSeat, "trip_id")
    seat_id_column = _required_column(TripSeat, "id")

    converted_trip_id = _coerce_identifier(
        trip_id,
        trip_id_column,
    )

    try:
        trip = db.scalar(
            select(Trip).where(
                trip_id_column == converted_trip_id
            )
        )

        if trip is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Trip not found.",
            )

        seats = list(
            db.scalars(
                select(TripSeat)
                .where(
                    seat_trip_id_column == converted_trip_id
                )
                .order_by(seat_id_column.asc())
            ).all()
        )

        seat_items: list[dict[str, Any]] = []

        for seat in seats:
            seat_items.append({
                "id": str(seat.id),
                "trip_id": str(seat.trip_id),
                "seat_label": seat.seat_label,
                "seat_status": _json_value(seat.seat_status),
                "seat_class": seat.seat_class,
                "extra_fare": _json_value(seat.extra_fare),
            })

        return {
            "trip_id": str(trip.id),
            "currency": str(trip.currency).strip(),
            "base_fare": _json_value(trip.fare),
            "seat_count": len(seat_items),
            "seats": seat_items,
        }

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception(
            "Failed to list seats for trip %s",
            trip_id,
        )
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Seat availability is temporarily unavailable.",
        ) from None


# ===========================================================================
# Trip details
# ===========================================================================

@router.get(
    "/{trip_id}",
    summary="Get trip details",
    description=(
        "Return the trip information including route, stop, operator, and vehicle "
        "details for a single trip identifier."
    ),
)
def get_trip(
    trip_id: str,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Retrieve a trip by its primary key."""
    primary_key = _required_column(Trip, "id")
    converted_id = _coerce_identifier(trip_id, primary_key)

    try:
        statement = select(Trip).where(primary_key == converted_id)
        trip = db.scalar(statement)

        if trip is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Trip not found.",
            )

        return _serialize_trip(trip, db)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to retrieve trip %s", trip_id)
        raise _database_error("get_trip") from None


# ===========================================================================
# Update trip departure time to a future timestamp
# ===========================================================================

@router.patch(
    "/{trip_id}",
    summary="Update trip departure time",
    description=(
        "Update a trip's departure_at (and keep scheduled_arrival_at valid) "
        "to a future timestamp and persist the change in PostgreSQL."
    ),
)
def update_trip_departure(
    trip_id: str,
    payload: TripDepartureUpdate,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Update departure_at and scheduled_arrival_at for a trip."""
    primary_key = _required_column(Trip, "id")
    departure_column = _required_column(Trip, "departure_at")
    converted_id = _coerce_identifier(trip_id, primary_key)

    future_departure_utc = _validate_future_departure(payload.departure_at)

    try:
        trip = db.scalar(select(Trip).where(primary_key == converted_id))

        if trip is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Trip not found.",
            )

        old_departure_raw = getattr(trip, "departure_at", None)
        future_arrival_utc = _compute_updated_arrival_utc(
            trip,
            old_departure_raw,
            future_departure_utc,
            db,
        )

        dep_val = _format_for_column(future_departure_utc, departure_column)
        arrival_column = _model_column(Trip, "scheduled_arrival_at")
        arr_val = (
            _format_for_column(future_arrival_utc, arrival_column)
            if arrival_column is not None
            else None
        )

        status_val = _clean_text(getattr(trip, "status", None))
        new_status = (
            "scheduled"
            if (status_val and status_val.lower() == "departed")
            else status_val
        )

        if arr_val is not None:
            db.execute(
                text(
                    """
                    UPDATE trips
                    SET departure_at = :dep_at,
                        scheduled_arrival_at = :arr_at,
                        status = COALESCE(:new_status, status)
                    WHERE id = :trip_id
                    """
                ),
                {
                    "dep_at": dep_val,
                    "arr_at": arr_val,
                    "new_status": new_status,
                    "trip_id": converted_id,
                },
            )
        else:
            db.execute(
                text(
                    """
                    UPDATE trips
                    SET departure_at = :dep_at,
                        status = COALESCE(:new_status, status)
                    WHERE id = :trip_id
                    """
                ),
                {
                    "dep_at": dep_val,
                    "new_status": new_status,
                    "trip_id": converted_id,
                },
            )

        db.commit()
        db.expire_all()

        updated_trip = db.scalar(select(Trip).where(primary_key == converted_id))
        if updated_trip is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Trip not found.",
            )

        logger.info(
            "Updated departure_at for trip_id=%s to %s (arrival=%s)",
            updated_trip.id,
            future_departure_utc.isoformat(),
            future_arrival_utc.isoformat(),
        )

        return _serialize_trip(updated_trip, db)

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError:
        db.rollback()
        logger.exception("Failed to update departure_at for trip %s", trip_id)
        raise _database_error("update_trip_departure") from None