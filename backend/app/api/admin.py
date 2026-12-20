"""
SmartTrip Ethiopia — Administrative Operations API.

Read-only administrative access to bookings, payments, tickets,
and support requests.

Security:
- Every endpoint requires an active administrator through CurrentAdmin.
- Only explicitly registered ORM models are accessible.
- Sensitive payment, authentication, and ticket-token fields are excluded.
- All list endpoints are paginated.
- No booking, payment, refund, or ticket state is modified here.
"""

from __future__ import annotations

import logging
from datetime import date, datetime
from decimal import Decimal
from enum import Enum
from typing import Any
from uuid import UUID

from fastapi import APIRouter, HTTPException, Query, status
from sqlalchemy import func, inspect, or_, select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import CurrentAdmin, DatabaseSession
from app.models import Booking, Payment, SupportRequest, Ticket

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/admin",
    tags=["Admin Operations"],
)

DEFAULT_PAGE_SIZE = 20
MAX_PAGE_SIZE = 100

SENSITIVE_FIELDS = {
    "password",
    "password_hash",
    "hashed_password",
    "secret",
    "secret_key",
    "access_token",
    "refresh_token",
    "token",
    "token_hash",
    "reset_token",
    "verification_token",
    "qr_token",
    "qr_token_hash",
    "private_key",
    "api_key",
    "idempotency_key",
    "provider_response",
}

RESOURCE_CONFIG: dict[str, dict[str, Any]] = {
    "bookings": {
        "model": Booking,
        "search_fields": (
            "booking_reference",
            "passenger_name",
            "passenger_phone",
            "passenger_email",
        ),
    },
    "payments": {
        "model": Payment,
        "search_fields": (
            "provider_transaction_id",
            "merchant_reference",
            "provider_name",
        ),
    },
    "tickets": {
        "model": Ticket,
        "search_fields": ("ticket_number",),
    },
    "support-requests": {
        "model": SupportRequest,
        "search_fields": ("subject", "message", "status", "priority"),
    },
}


def _json_value(value: Any) -> Any:
    """Convert supported database values into JSON-safe values."""
    if value is None:
        return None

    if isinstance(value, Enum):
        return value.value

    if isinstance(value, UUID):
        return str(value)

    if isinstance(value, (datetime, date)):
        return value.isoformat()

    if isinstance(value, Decimal):
        # Preserve monetary precision.
        return str(value)

    if isinstance(value, bytes):
        return "[binary data omitted]"

    if isinstance(value, (str, int, float, bool)):
        return value

    return str(value)


def _serialize(record: Any) -> dict[str, Any]:
    """Serialize mapped columns only, excluding sensitive fields."""
    result: dict[str, Any] = {}

    for column in inspect(type(record)).columns:
        field_name = column.key

        if field_name.lower() in SENSITIVE_FIELDS:
            continue

        result[field_name] = _json_value(
            getattr(record, field_name)
        )

    return result


def _get_config(resource: str) -> dict[str, Any]:
    """Resolve a resource from the fixed allowlist."""
    config = RESOURCE_CONFIG.get(resource)

    if config is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Administrative resource not found.",
        )

    return config


def _build_search_filter(
    model: type,
    fields: tuple[str, ...],
    search: str,
) -> Any:
    """Build search expressions using only explicitly allowed fields."""
    expressions = []

    for field_name in fields:
        column = getattr(model, field_name, None)

        if column is not None:
            expressions.append(
                column.ilike(f"%{search.strip()}%")
            )

    if not expressions:
        return None

    return or_(*expressions)


def _list_records(
    *,
    resource: str,
    db: Session,
    page: int,
    page_size: int,
    status_filter: str | None,
    search: str | None,
) -> dict[str, Any]:
    """Shared, paginated, read-only administrative listing."""
    config = _get_config(resource)
    model = config["model"]

    try:
        conditions = []

        if status_filter is not None:
            status_column = getattr(model, "status", None)

            if status_column is None:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    detail="Status filtering is not supported for this resource.",
                )

            conditions.append(
                status_column == status_filter.strip()
            )

        if search and search.strip():
            search_filter = _build_search_filter(
                model,
                config["search_fields"],
                search,
            )

            if search_filter is not None:
                conditions.append(search_filter)

        statement = select(model)
        count_statement = (
            select(func.count()).select_from(model)
        )

        if conditions:
            statement = statement.where(*conditions)
            count_statement = count_statement.where(*conditions)

        total = int(db.scalar(count_statement) or 0)

        created_at = getattr(model, "created_at", None)
        primary_keys = inspect(model).primary_key

        if created_at is not None:
            statement = statement.order_by(created_at.desc())
        elif len(primary_keys) == 1:
            statement = statement.order_by(
                getattr(model, primary_keys[0].key).desc()
            )

        records = list(
            db.scalars(
                statement
                .offset((page - 1) * page_size)
                .limit(page_size)
            ).all()
        )

        return {
            "resource": resource,
            "items": [_serialize(record) for record in records],
            "pagination": {
                "page": page,
                "page_size": page_size,
                "total_items": total,
                "total_pages": (
                    (total + page_size - 1) // page_size
                ),
            },
            "filters": {
                "status": status_filter,
                "search": search,
            },
        }

    except HTTPException:
        raise

    except SQLAlchemyError as exc:
        logger.exception(
            "Admin listing failed for resource '%s'.",
            resource,
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve administrative records.",
        ) from exc


def _get_record(
    *,
    resource: str,
    resource_id: UUID,
    db: Session,
) -> dict[str, Any]:
    """Retrieve one administrative record by UUID."""
    config = _get_config(resource)
    model = config["model"]

    try:
        primary_keys = inspect(model).primary_key

        if len(primary_keys) != 1:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Unsupported resource primary-key configuration.",
            )

        primary_key = getattr(model, primary_keys[0].key)

        record = db.scalar(
            select(model).where(primary_key == resource_id)
        )

        if record is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Record not found.",
            )

        return {
            "resource": resource,
            "item": _serialize(record),
        }

    except HTTPException:
        raise

    except SQLAlchemyError as exc:
        logger.exception(
            "Admin detail lookup failed: resource=%s id=%s",
            resource,
            resource_id,
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve the administrative record.",
        ) from exc


def _list_endpoint(
    resource: str,
    admin: CurrentAdmin,
    db: DatabaseSession,
    page: int,
    page_size: int,
    status_filter: str | None,
    search: str | None,
) -> dict[str, Any]:
    """Internal endpoint adapter."""
    return _list_records(
        resource=resource,
        db=db,
        page=page,
        page_size=page_size,
        status_filter=status_filter,
        search=search,
    )


@router.get(
    "/bookings",
    summary="List bookings for administrators",
)
def list_bookings(
    admin: CurrentAdmin,
    db: DatabaseSession,
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    status_filter: str | None = Query(
        None, alias="status", min_length=1, max_length=40
    ),
    search: str | None = Query(None, min_length=1, max_length=120),
) -> dict[str, Any]:
    return _list_records(
        resource="bookings",
        db=db,
        page=page,
        page_size=page_size,
        status_filter=status_filter,
        search=search,
    )


@router.get(
    "/bookings/{resource_id}",
    summary="Get booking details for administrators",
)
def get_booking(
    resource_id: UUID,
    admin: CurrentAdmin,
    db: DatabaseSession,
) -> dict[str, Any]:
    return _get_record(
        resource="bookings",
        resource_id=resource_id,
        db=db,
    )


@router.get(
    "/payments",
    summary="List payment records for administrators",
)
def list_payments(
    admin: CurrentAdmin,
    db: DatabaseSession,
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    status_filter: str | None = Query(
        None, alias="status", min_length=1, max_length=40
    ),
    search: str | None = Query(None, min_length=1, max_length=120),
) -> dict[str, Any]:
    return _list_records(
        resource="payments",
        db=db,
        page=page,
        page_size=page_size,
        status_filter=status_filter,
        search=search,
    )


@router.get(
    "/payments/{resource_id}",
    summary="Get payment details for administrators",
)
def get_payment(
    resource_id: UUID,
    admin: CurrentAdmin,
    db: DatabaseSession,
) -> dict[str, Any]:
    return _get_record(
        resource="payments",
        resource_id=resource_id,
        db=db,
    )


@router.get(
    "/tickets",
    summary="List tickets for administrators",
)
def list_tickets(
    admin: CurrentAdmin,
    db: DatabaseSession,
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    status_filter: str | None = Query(
        None, alias="status", min_length=1, max_length=40
    ),
    search: str | None = Query(None, min_length=1, max_length=120),
) -> dict[str, Any]:
    return _list_records(
        resource="tickets",
        db=db,
        page=page,
        page_size=page_size,
        status_filter=status_filter,
        search=search,
    )


@router.get(
    "/tickets/{resource_id}",
    summary="Get ticket details for administrators",
)
def get_ticket(
    resource_id: UUID,
    admin: CurrentAdmin,
    db: DatabaseSession,
) -> dict[str, Any]:
    return _get_record(
        resource="tickets",
        resource_id=resource_id,
        db=db,
    )


@router.get(
    "/support-requests",
    summary="List support requests for administrators",
)
def list_support_requests(
    admin: CurrentAdmin,
    db: DatabaseSession,
    page: int = Query(1, ge=1),
    page_size: int = Query(DEFAULT_PAGE_SIZE, ge=1, le=MAX_PAGE_SIZE),
    status_filter: str | None = Query(
        None, alias="status", min_length=1, max_length=40
    ),
    search: str | None = Query(None, min_length=1, max_length=120),
) -> dict[str, Any]:
    return _list_records(
        resource="support-requests",
        db=db,
        page=page,
        page_size=page_size,
        status_filter=status_filter,
        search=search,
    )


@router.get(
    "/support-requests/{resource_id}",
    summary="Get support request details for administrators",
)
def get_support_request(
    resource_id: UUID,
    admin: CurrentAdmin,
    db: DatabaseSession,
) -> dict[str, Any]:
    return _get_record(
        resource="support-requests",
        resource_id=resource_id,
        db=db,
    )