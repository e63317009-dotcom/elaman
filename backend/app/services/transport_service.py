
"""
SmartTrip Ethiopia — Transport service.

Provides database operations for:
- Transport companies
- Vehicles
- Bus stops
- Routes and route-stop records
- Nearby bus-stop searches using PostGIS

This service does not create, drop, or alter database tables.
"""

from __future__ import annotations

from typing import Any

from fastapi import HTTPException, status
from geoalchemy2 import Geography
from sqlalchemy import (
    Select,
    cast,
    func,
    inspect as sqlalchemy_inspect,
    select,
)
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.models import (
    Route,
    RouteStop,
    Stop,
    TransportCompany,
    Vehicle,
)


# ---------------------------------------------------------------------------
# Shared helpers
# ---------------------------------------------------------------------------

DEFAULT_PAGE_SIZE = 20
MAX_PAGE_SIZE = 100


def _not_found(resource: str) -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_404_NOT_FOUND,
        detail=f"{resource} was not found.",
    )


def _database_unavailable() -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail="The transport service is temporarily unavailable.",
    )


def _validate_pagination(
    page: int,
    page_size: int,
) -> tuple[int, int]:
    if page < 1:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Page must be greater than or equal to 1.",
        )

    if not 1 <= page_size <= MAX_PAGE_SIZE:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Page size must be between 1 and {MAX_PAGE_SIZE}.",
        )

    return (page - 1) * page_size, page_size


def _column(model: type, *candidate_names: str) -> Any | None:
    """Return the first mapped column matching one of the supplied names."""
    mapper = sqlalchemy_inspect(model)

    for name in candidate_names:
        if name in mapper.column_attrs:
            return getattr(model, name)

    return None


def _required_column(model: type, *candidate_names: str) -> Any:
    column = _column(model, *candidate_names)

    if column is None:
        raise RuntimeError(
            f"{model.__name__} is missing an expected mapped column. "
            f"Checked: {', '.join(candidate_names)}"
        )

    return column


def _apply_active_filter(
    statement: Select,
    model: type,
) -> Select:
    """
    Exclude soft-deleted records and inactive records when the model
    provides corresponding columns.
    """
    deleted_column = _column(model, "deleted_at")

    if deleted_column is not None:
        statement = statement.where(deleted_column.is_(None))

    active_column = _column(model, "is_active", "active")

    if active_column is not None:
        statement = statement.where(active_column.is_(True))
        return statement

    status_column = _column(model, "status", "vehicle_status")

    if status_column is not None:
        # Compare against the existing database enum/string representation.
        statement = statement.where(
            func.lower(status_column.cast(str)) == "active"
        )

    return statement


def _safe_database_operation(operation: Any) -> Any:
    """Translate database failures without exposing SQL or credentials."""
    try:
        return operation()
    except HTTPException:
        raise
    except SQLAlchemyError:
        raise _database_unavailable() from None


def _get_by_id(
    db: Session,
    model: type,
    record_id: Any,
    resource_name: str,
) -> Any:
    primary_key = _required_column(model, "id")

    def operation() -> Any:
        statement = select(model).where(primary_key == record_id)
        statement = _apply_active_filter(statement, model)
        record = db.scalar(statement)

        if record is None:
            raise _not_found(resource_name)

        return record

    return _safe_database_operation(operation)


def _list_records(
    db: Session,
    model: type,
    *,
    page: int = 1,
    page_size: int = DEFAULT_PAGE_SIZE,
    filters: list[Any] | None = None,
    active_only: bool = True,
) -> dict[str, Any]:
    offset, limit = _validate_pagination(page, page_size)
    primary_key = _required_column(model, "id")

    def operation() -> dict[str, Any]:
        statement = select(model)

        if active_only:
            statement = _apply_active_filter(statement, model)

        if filters:
            for condition in filters:
                statement = statement.where(condition)

        count_statement = select(func.count()).select_from(
            statement.order_by(None).subquery()
        )

        total = db.scalar(count_statement) or 0

        statement = (
            statement.order_by(primary_key)
            .offset(offset)
            .limit(limit)
        )

        items = list(db.scalars(statement).all())

        return {
            "items": items,
            "total": total,
            "page": page,
            "page_size": limit,
            "pages": (total + limit - 1) // limit,
        }

    return _safe_database_operation(operation)


def _optional_text_filter(
    model: type,
    value: str | None,
    *column_names: str,
) -> list[Any]:
    """Build a case-insensitive partial-match filter if a column exists."""
    if value is None or not value.strip():
        return []

    column = _column(model, *column_names)

    if column is None:
        raise RuntimeError(
            f"{model.__name__} has no searchable column among "
            f"{', '.join(column_names)}."
        )

    return [column.ilike(f"%{value.strip()}%")]


def _optional_exact_filter(
    model: type,
    value: Any | None,
    *column_names: str,
) -> list[Any]:
    if value is None:
        return []

    column = _column(model, *column_names)

    if column is None:
        raise RuntimeError(
            f"{model.__name__} has no filter column among "
            f"{', '.join(column_names)}."
        )

    return [column == value]


# ---------------------------------------------------------------------------
# Transport companies
# ---------------------------------------------------------------------------

def list_transport_companies(
    db: Session,
    *,
    page: int = 1,
    page_size: int = DEFAULT_PAGE_SIZE,
    search: str | None = None,
) -> dict[str, Any]:
    filters = _optional_text_filter(
        TransportCompany,
        search,
        "name",
        "company_name",
    )

    return _list_records(
        db,
        TransportCompany,
        page=page,
        page_size=page_size,
        filters=filters,
    )


def get_transport_company(
    db: Session,
    company_id: Any,
) -> TransportCompany:
    return _get_by_id(
        db,
        TransportCompany,
        company_id,
        "Transport company",
    )


# ---------------------------------------------------------------------------
# Vehicles
# ---------------------------------------------------------------------------

def list_vehicles(
    db: Session,
    *,
    page: int = 1,
    page_size: int = DEFAULT_PAGE_SIZE,
    company_id: Any | None = None,
    search: str | None = None,
) -> dict[str, Any]:
    filters: list[Any] = []

    filters.extend(
        _optional_exact_filter(
            Vehicle,
            company_id,
            "company_id",
            "transport_company_id",
        )
    )

    filters.extend(
        _optional_text_filter(
            Vehicle,
            search,
            "plate_number",
            "registration_number",
            "vehicle_name",
        )
    )

    return _list_records(
        db,
        Vehicle,
        page=page,
        page_size=page_size,
        filters=filters,
    )


def get_vehicle(
    db: Session,
    vehicle_id: Any,
) -> Vehicle:
    return _get_by_id(db, Vehicle, vehicle_id, "Vehicle")


# ---------------------------------------------------------------------------
# Bus stops
# ---------------------------------------------------------------------------

def list_stops(
    db: Session,
    *,
    page: int = 1,
    page_size: int = DEFAULT_PAGE_SIZE,
    search: str | None = None,
    city: str | None = None,
) -> dict[str, Any]:
    filters: list[Any] = []

    filters.extend(
        _optional_text_filter(
            Stop,
            search,
            "name",
            "stop_name",
        )
    )

    filters.extend(
        _optional_text_filter(
            Stop,
            city,
            "city",
            "city_name",
            "region",
        )
    )

    return _list_records(
        db,
        Stop,
        page=page,
        page_size=page_size,
        filters=filters,
    )


def get_stop(
    db: Session,
    stop_id: Any,
) -> Stop:
    return _get_by_id(db, Stop, stop_id, "Bus stop")


def find_nearby_stops(
    db: Session,
    *,
    latitude: float,
    longitude: float,
    radius_meters: float = 5000,
    limit: int = 20,
) -> list[dict[str, Any]]:
    """
    Find nearby stops using PostGIS geography distance.

    Coordinates must be WGS84 latitude/longitude.
    Distances are measured in meters.
    """
    if not -90 <= latitude <= 90:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Latitude must be between -90 and 90.",
        )

    if not -180 <= longitude <= 180:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Longitude must be between -180 and 180.",
        )

    if not 0 < radius_meters <= 100_000:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Radius must be greater than 0 and at most 100000 meters.",
        )

    if not 1 <= limit <= MAX_PAGE_SIZE:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=f"Limit must be between 1 and {MAX_PAGE_SIZE}.",
        )

    location_column = _column(
        Stop,
        "location",
        "coordinates",
        "geography",
        "point",
    )

    if location_column is None:
        raise RuntimeError(
            "Stop model has no mapped geographic column."
        )

    point = func.ST_SetSRID(
        func.ST_MakePoint(longitude, latitude),
        4326,
    )

    user_location = cast(
        point,
        Geography(geometry_type="POINT", srid=4326),
    )

    distance = func.ST_Distance(
        location_column,
        user_location,
    ).label("distance_meters")

    def operation() -> list[dict[str, Any]]:
        statement = (
            select(Stop, distance)
            .where(
                func.ST_DWithin(
                    location_column,
                    user_location,
                    radius_meters,
                )
            )
            .order_by(distance)
            .limit(limit)
        )

        statement = _apply_active_filter(statement, Stop)

        rows = db.execute(statement).all()

        return [
            {
                "stop": stop,
                "distance_meters": round(float(meters), 2),
            }
            for stop, meters in rows
        ]

    return _safe_database_operation(operation)


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------

def list_routes(
    db: Session,
    *,
    page: int = 1,
    page_size: int = DEFAULT_PAGE_SIZE,
    company_id: Any | None = None,
    origin_stop_id: Any | None = None,
    destination_stop_id: Any | None = None,
    search: str | None = None,
) -> dict[str, Any]:
    filters: list[Any] = []

    filters.extend(
        _optional_exact_filter(
            Route,
            company_id,
            "company_id",
            "transport_company_id",
        )
    )

    filters.extend(
        _optional_exact_filter(
            Route,
            origin_stop_id,
            "origin_stop_id",
            "start_stop_id",
        )
    )

    filters.extend(
        _optional_exact_filter(
            Route,
            destination_stop_id,
            "destination_stop_id",
            "end_stop_id",
        )
    )

    filters.extend(
        _optional_text_filter(
            Route,
            search,
            "name",
            "route_name",
            "origin",
            "destination",
        )
    )

    return _list_records(
        db,
        Route,
        page=page,
        page_size=page_size,
        filters=filters,
    )


def get_route(
    db: Session,
    route_id: Any,
) -> Route:
    return _get_by_id(db, Route, route_id, "Route")


def list_route_stops(
    db: Session,
    route_id: Any,
) -> list[RouteStop]:
    """Return the stop-order records for a route."""
    route_id_column = _required_column(
        RouteStop,
        "route_id",
    )

    order_column = _column(
        RouteStop,
        "stop_order",
        "sequence_number",
        "sequence",
        "position",
    )

    def operation() -> list[RouteStop]:
        # Verify that the parent route exists.
        get_route(db, route_id)

        statement = select(RouteStop).where(
            route_id_column == route_id
        )

        if order_column is not None:
            statement = statement.order_by(order_column)

        return list(db.scalars(statement).all())

    return _safe_database_operation(operation)


# ---------------------------------------------------------------------------
# Route search by stop pair
# ---------------------------------------------------------------------------

def find_routes_between_stops(
    db: Session,
    *,
    origin_stop_id: Any,
    destination_stop_id: Any,
    page: int = 1,
    page_size: int = DEFAULT_PAGE_SIZE,
) -> dict[str, Any]:
    """
    Find routes that contain both requested stops in the correct order.

    RouteStop must provide route_id, stop_id and an ordering column.
    """
    offset, limit = _validate_pagination(page, page_size)

    route_id_column = _required_column(RouteStop, "route_id")
    stop_id_column = _required_column(RouteStop, "stop_id")
    order_column = _required_column(
        RouteStop,
        "stop_order",
        "sequence_number",
        "sequence",
        "position",
    )

    def operation() -> dict[str, Any]:
        origin_subquery = (
            select(
                route_id_column.label("route_id"),
                order_column.label("origin_order"),
            )
            .where(stop_id_column == origin_stop_id)
            .subquery()
        )

        destination_subquery = (
            select(
                route_id_column.label("route_id"),
                order_column.label("destination_order"),
            )
            .where(stop_id_column == destination_stop_id)
            .subquery()
        )

        route_id = _required_column(Route, "id")

        statement = (
            select(Route)
            .join(
                origin_subquery,
                route_id == origin_subquery.c.route_id,
            )
            .join(
                destination_subquery,
                route_id == destination_subquery.c.route_id,
            )
            .where(
                origin_subquery.c.origin_order
                < destination_subquery.c.destination_order
            )
        )

        statement = _apply_active_filter(statement, Route)

        count_statement = select(func.count()).select_from(
            statement.order_by(None).subquery()
        )

        total = db.scalar(count_statement) or 0

        routes = list(
            db.scalars(
                statement.order_by(route_id)
                .offset(offset)
                .limit(limit)
            ).all()
        )

        return {
            "items": routes,
            "total": total,
            "page": page,
            "page_size": limit,
            "pages": (total + limit - 1) // limit,
        }

    return _safe_database_operation(operation)
