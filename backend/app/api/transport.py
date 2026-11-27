
"""
SmartTrip Ethiopia — Transport API
===================================

Purpose:
    Expose transport-related read APIs for the Flutter mobile application.

Resources:
    - Transport companies
    - Vehicles
    - Bus stops
    - Nearby bus stops using PostGIS
    - Routes
    - Ordered stops belonging to a route
    - Routes connecting two stops

Architecture:
    Flutter/Dart
        -> FastAPI router
        -> Transport service
        -> SQLAlchemy ORM
        -> PostgreSQL/PostGIS

Design principles:
    - Validate external input.
    - Delegate database operations to the service layer.
    - Avoid direct SQL in the API layer.
    - Do not expose ORM relationships or arbitrary object attributes.
    - Do not expose sensitive fields.
    - Return predictable JSON responses.
    - Never create, drop, or alter database tables here.
"""

from __future__ import annotations

import logging
from datetime import date, datetime
from decimal import Decimal
from enum import Enum
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import inspect as sqlalchemy_inspect
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import Route, Stop, TransportCompany, Vehicle
from app.services import transport_service

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/transport",
    tags=["Transport"],
    responses={
        400: {"description": "Invalid request"},
        404: {"description": "Resource not found"},
        422: {"description": "Validation error"},
        500: {"description": "Unexpected server error"},
        503: {"description": "Transport service unavailable"},
    },
)

DEFAULT_PAGE_SIZE = 20
MAX_PAGE_SIZE = 100
MAX_SEARCH_LENGTH = 120
DEFAULT_NEARBY_RADIUS_METERS = 5000.0
MAX_NEARBY_RADIUS_METERS = 100000.0

SENSITIVE_FIELD_NAMES = {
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

SPATIAL_FIELD_NAMES = {
    "location",
    "coordinates",
    "geography",
    "geometry",
    "geom",
    "point",
}


# ===========================================================================
# Shared response and serialization helpers
# ===========================================================================

def _json_value(value: Any) -> Any:
    """Convert common Python/SQLAlchemy scalar values to JSON-safe values."""
    if isinstance(value, Enum):
        return value.value

    if isinstance(value, (UUID, Decimal, datetime, date)):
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


def _serialize_model(record: Any) -> dict[str, Any]:
    """
    Serialize mapped columns only.

    Relationships are intentionally excluded. Spatial columns are also
    excluded because they need explicit GeoJSON or coordinate conversion.

    Public API schemas should replace this generic serializer as the project
    grows, especially for fields requiring strict response contracts.
    """
    if record is None:
        return {}

    try:
        mapper = sqlalchemy_inspect(type(record))
    except (SQLAlchemyError, TypeError, ValueError):
        logger.exception("Unable to inspect a transport model")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to serialize the requested resource.",
        ) from None

    result: dict[str, Any] = {}

    for attribute in mapper.column_attrs:
        field_name = attribute.key
        normalized_name = field_name.lower()

        if normalized_name in SENSITIVE_FIELD_NAMES:
            continue

        if normalized_name in SPATIAL_FIELD_NAMES:
            continue

        try:
            value = getattr(record, field_name)
        except Exception:
            logger.exception(
                "Failed reading mapped field %s from %s",
                field_name,
                type(record).__name__,
            )
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Unable to serialize the requested resource.",
            ) from None

        result[field_name] = _json_value(value)

    return result


def _serialize_page(result: dict[str, Any]) -> dict[str, Any]:
    """Serialize a service-layer pagination result."""
    items = result.get("items")

    if not isinstance(items, (list, tuple)):
        logger.error("Transport service returned an invalid paginated result")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="The transport service returned an invalid response.",
        )

    return {
        "items": [_serialize_model(item) for item in items],
        "pagination": {
            "page": result.get("page", 1),
            "page_size": result.get("page_size", len(items)),
            "total": result.get("total", len(items)),
            "pages": result.get("pages", 1 if items else 0),
        },
    }


def _serialize_collection(
    items: list[Any],
    *,
    extra: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Return a consistent response for a non-paginated collection."""
    response: dict[str, Any] = {
        "items": [_serialize_model(item) for item in items],
        "count": len(items),
    }

    if extra:
        response.update(extra)

    return response


def _coerce_id(model: type, raw_id: str) -> Any:
    """
    Convert a URL identifier to the SQLAlchemy primary-key Python type.

    Supports the common integer, string, and UUID primary-key types.
    """
    try:
        mapper = sqlalchemy_inspect(model)

        if len(mapper.primary_key) != 1:
            raise RuntimeError(
                f"{model.__name__} must have a single primary key."
            )

        primary_key_column = mapper.primary_key[0]

        try:
            python_type = primary_key_column.type.python_type
        except (AttributeError, NotImplementedError):
            return raw_id

        if python_type is UUID:
            return UUID(raw_id)

        if python_type is int:
            # Reject decimal-looking identifiers such as "12.5".
            return int(raw_id)

        if python_type is str:
            return raw_id

        return raw_id

    except (ValueError, TypeError, OverflowError):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="The supplied identifier has an invalid format.",
        ) from None


def _optional_id(model: type, raw_id: str | None) -> Any | None:
    if raw_id is None:
        return None

    return _coerce_id(model, raw_id)


def _validate_distinct_stops(
    origin_stop_id: Any,
    destination_stop_id: Any,
) -> None:
    if origin_stop_id == destination_stop_id:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Origin and destination must be different stops.",
        )


def _log_unexpected_error(
    operation: str,
    exc: Exception,
) -> None:
    """
    Log an unexpected failure without returning internal exception details.

    Expected HTTPException responses should normally be raised directly by
    service functions and are not converted into generic errors.
    """
    logger.error(
        "Transport API operation failed: %s (%s)",
        operation,
        type(exc).__name__,
        exc_info=True,
    )


# ===========================================================================
# Transport companies
# ===========================================================================

@router.get(
    "/companies",
    summary="List transport companies",
    description="Return a paginated list of transport companies.",
    response_description="Transport companies and pagination metadata.",
)
def list_transport_companies(
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    search: str | None = Query(None, max_length=MAX_SEARCH_LENGTH),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """List transport companies with optional text search."""
    try:
        result = transport_service.list_transport_companies(
            db,
            page=page,
            page_size=page_size,
            search=search,
        )
        return _serialize_page(result)

    except HTTPException:
        raise
    except SQLAlchemyError:
        _log_unexpected_error("list_transport_companies", SQLAlchemyError())
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Transport companies are temporarily unavailable.",
        ) from None


@router.get(
    "/companies/{company_id}",
    summary="Get a transport company",
)
def get_transport_company(
    company_id: str,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return one transport company."""
    record_id = _coerce_id(TransportCompany, company_id)

    try:
        record = transport_service.get_transport_company(db, record_id)
        return _serialize_model(record)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to retrieve transport company")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="The transport company is temporarily unavailable.",
        ) from None


# ===========================================================================
# Vehicles
# ===========================================================================

@router.get(
    "/vehicles",
    summary="List vehicles",
)
def list_vehicles(
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    company_id: str | None = Query(None),
    search: str | None = Query(None, max_length=MAX_SEARCH_LENGTH),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """List vehicles, optionally filtering by company or vehicle text."""
    converted_company_id = _optional_id(TransportCompany, company_id)

    try:
        result = transport_service.list_vehicles(
            db,
            page=page,
            page_size=page_size,
            company_id=converted_company_id,
            search=search,
        )
        return _serialize_page(result)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to list vehicles")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Vehicles are temporarily unavailable.",
        ) from None


@router.get(
    "/vehicles/{vehicle_id}",
    summary="Get a vehicle",
)
def get_vehicle(
    vehicle_id: str,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return one vehicle."""
    record_id = _coerce_id(Vehicle, vehicle_id)

    try:
        record = transport_service.get_vehicle(db, record_id)
        return _serialize_model(record)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to retrieve vehicle")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="The vehicle is temporarily unavailable.",
        ) from None


# ===========================================================================
# Bus stops
# ===========================================================================

@router.get(
    "/stops",
    summary="List bus stops",
)
def list_stops(
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    search: str | None = Query(None, max_length=MAX_SEARCH_LENGTH),
    city: str | None = Query(None, max_length=MAX_SEARCH_LENGTH),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """List bus stops with optional name and city filters."""
    try:
        result = transport_service.list_stops(
            db,
            page=page,
            page_size=page_size,
            search=search,
            city=city,
        )
        return _serialize_page(result)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to list bus stops")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Bus stops are temporarily unavailable.",
        ) from None


@router.get(
    "/stops/nearby",
    summary="Find nearby bus stops",
    description=(
        "Find bus stops near WGS84 coordinates. "
        "The service measures distance using PostGIS."
    ),
)
def find_nearby_stops(
    latitude: float = Query(..., ge=-90, le=90),
    longitude: float = Query(..., ge=-180, le=180),
    radius_meters: float = Query(
        DEFAULT_NEARBY_RADIUS_METERS,
        gt=0,
        le=MAX_NEARBY_RADIUS_METERS,
    ),
    limit: int = Query(20, ge=1, le=MAX_PAGE_SIZE),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """
    Find stops near a coordinate.

    Longitude is passed before latitude when constructing geographic points
    inside the service, as required by standard GIS coordinate ordering.
    """
    try:
        results = transport_service.find_nearby_stops(
            db,
            latitude=latitude,
            longitude=longitude,
            radius_meters=radius_meters,
            limit=limit,
        )

        items = []

        for item in results:
            stop = item["stop"]
            distance = item["distance_meters"]

            items.append(
                {
                    "stop": _serialize_model(stop),
                    "distance_meters": float(distance),
                }
            )

        return {
            "items": items,
            "count": len(items),
            "search": {
                "latitude": latitude,
                "longitude": longitude,
                "radius_meters": radius_meters,
            },
        }

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to search nearby bus stops")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Nearby bus stops are temporarily unavailable.",
        ) from None


@router.get(
    "/stops/{stop_id}",
    summary="Get a bus stop",
)
def get_stop(
    stop_id: str,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return one bus stop."""
    record_id = _coerce_id(Stop, stop_id)

    try:
        record = transport_service.get_stop(db, record_id)
        return _serialize_model(record)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to retrieve bus stop")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="The bus stop is temporarily unavailable.",
        ) from None


# ===========================================================================
# Routes
# ===========================================================================

@router.get(
    "/routes",
    summary="List routes",
    description=(
        "List routes with optional company, origin, destination, "
        "and text-search filters."
    ),
)
def list_routes(
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    company_id: str | None = Query(None),
    origin_stop_id: str | None = Query(None),
    destination_stop_id: str | None = Query(None),
    search: str | None = Query(None, max_length=MAX_SEARCH_LENGTH),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """List routes through the existing transport service."""
    try:
        result = transport_service.list_routes(
            db,
            page=page,
            page_size=page_size,
            company_id=_optional_id(TransportCompany, company_id),
            origin_stop_id=_optional_id(Stop, origin_stop_id),
            destination_stop_id=_optional_id(Stop, destination_stop_id),
            search=search,
        )
        return _serialize_page(result)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to list routes")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Routes are temporarily unavailable.",
        ) from None


@router.get(
    "/routes/search",
    summary="Search routes between two stops",
    description=(
        "Return routes that visit the origin stop before the destination stop."
    ),
)
def search_routes_between_stops(
    origin_stop_id: str = Query(...),
    destination_stop_id: str = Query(...),
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Search for routes containing both stops in the requested order."""
    origin_id = _coerce_id(Stop, origin_stop_id)
    destination_id = _coerce_id(Stop, destination_stop_id)

    _validate_distinct_stops(origin_id, destination_id)

    try:
        result = transport_service.find_routes_between_stops(
            db,
            origin_stop_id=origin_id,
            destination_stop_id=destination_id,
            page=page,
            page_size=page_size,
        )

        return _serialize_page(result)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to search routes between stops")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Route search is temporarily unavailable.",
        ) from None


@router.get(
    "/routes/{route_id}/stops",
    summary="List stops along a route",
    description="Return route-stop records in their configured order.",
)
def list_route_stops(
    route_id: str,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return the ordered stop records for a route."""
    converted_route_id = _coerce_id(Route, route_id)

    try:
        records = transport_service.list_route_stops(
            db,
            converted_route_id,
        )

        return _serialize_collection(
            records,
            extra={"route_id": route_id},
        )

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to list route stops")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Route stops are temporarily unavailable.",
        ) from None


@router.get(
    "/routes/{route_id}",
    summary="Get a route",
)
def get_route(
    route_id: str,
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return one route."""
    converted_route_id = _coerce_id(Route, route_id)

    try:
        record = transport_service.get_route(db, converted_route_id)
        return _serialize_model(record)

    except HTTPException:
        raise
    except SQLAlchemyError:
        logger.exception("Failed to retrieve route")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="The route is temporarily unavailable.",
        ) from None
