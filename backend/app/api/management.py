
"""
SmartTrip Ethiopia — Administrative Management API
===================================================

Provides:
    - Administrative dashboard statistics.
    - Paginated user, company, vehicle, route, and trip listings.
    - Individual resource lookup.
    - Administrative audit-log viewing.
    - Administrator authorization and sensitive-field protection.
    - Safe database error handling and structured logging.

Architecture:
    FastAPI + SQLAlchemy 2.x + PostgreSQL

Security:
    - All endpoints require an authenticated administrator.
    - User password hashes and credential fields are never serialized.
    - Resource queries use ORM models rather than raw SQL.
    - Read operations are paginated to prevent unbounded queries.

Note:
    This module intentionally implements read-only management operations.
    Create, update, suspend, and delete operations must follow the exact
    database constraints and business rules of the existing application.
"""

from __future__ import annotations

import logging
from datetime import date, datetime
from decimal import Decimal
from enum import Enum
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import func, inspect, select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session
from sqlalchemy.sql.sqltypes import Enum as SQLAlchemyEnum

from app.database import get_db
from app.dependencies import get_current_user
from app.models import (
    AuditLog,
    Route,
    TransportCompany,
    Trip,
    User,
    Vehicle,
)

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/management",
    tags=["Management"],
)

DEFAULT_PAGE_SIZE = 20
MAX_PAGE_SIZE = 100

# Fields that must never be included in administrative API responses.
SENSITIVE_FIELD_NAMES = {
    "password",
    "password_hash",
    "hashed_password",
    "secret",
    "secret_key",
    "access_token",
    "refresh_token",
    "token_hash",
    "reset_token",
    "verification_token",
    "qr_token",
    "qr_token_hash",
    "private_key",
    "api_key",
}

# Explicit resource registry: clients cannot choose arbitrary ORM models.
RESOURCE_MODELS: dict[str, type] = {
    "users": User,
    "companies": TransportCompany,
    "vehicles": Vehicle,
    "routes": Route,
    "trips": Trip,
}


# ---------------------------------------------------------------------
# Serialization helpers
# ---------------------------------------------------------------------

def _serialize_value(value: Any) -> Any:
    """Convert common Python and SQLAlchemy values to JSON-safe values."""
    if value is None:
        return None

    if isinstance(value, Enum):
        return value.value

    if isinstance(value, UUID):
        return str(value)

    if isinstance(value, (datetime, date)):
        return value.isoformat()

    if isinstance(value, Decimal):
        # Keep monetary values exact; do not convert to binary float.
        return str(value)

    if isinstance(value, bytes):
        return "[binary data omitted]"

    if isinstance(value, (str, int, float, bool)):
        return value

    return str(value)


def _serialize_model(
    instance: Any,
    *,
    exclude_fields: set[str] | None = None,
) -> dict[str, Any]:
    """
    Serialize mapped columns only.

    ORM relationships are intentionally excluded to avoid accidental
    recursive serialization and unbounded database queries.
    """
    excluded = SENSITIVE_FIELD_NAMES | (exclude_fields or set())
    mapper = inspect(type(instance))

    result: dict[str, Any] = {}

    for column in mapper.columns:
        name = column.key

        if name.lower() in excluded:
            continue

        result[name] = _serialize_value(getattr(instance, name))

    return result


# ---------------------------------------------------------------------
# Authorization
# ---------------------------------------------------------------------

def _require_admin(current_user: Any) -> Any:
    """
    Verify that the authenticated account has administrator privileges.

    Role and status are checked from the authenticated ORM object.
    Missing authorization fields result in denial, not permission.
    """
    role = getattr(current_user, "role", None)
    account_status = getattr(current_user, "status", None)

    normalized_role = str(
        getattr(role, "value", role) or ""
    ).lower()

    normalized_status = str(
        getattr(account_status, "value", account_status) or ""
    ).lower()

    if normalized_role != "admin":
        logger.warning(
            "Management access denied: user_id=%s role=%s",
            getattr(current_user, "id", None),
            normalized_role or "unknown",
        )
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Administrator privileges are required.",
        )

    if normalized_status and normalized_status != "active":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="This account is not active.",
        )

    return current_user


def get_current_admin(
    current_user: Any = Depends(get_current_user),
) -> Any:
    """FastAPI dependency for all management endpoints."""
    return _require_admin(current_user)


# ---------------------------------------------------------------------
# Database helpers
# ---------------------------------------------------------------------

def _model_count(db: Session, model: type) -> int:
    """Count rows for a known ORM model."""
    return int(
        db.scalar(
            select(func.count()).select_from(model)
        ) or 0
    )


def _resource_model(resource: str) -> type:
    """Resolve a resource from the explicit allowlist."""
    model = RESOURCE_MODELS.get(resource)

    if model is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Management resource not found.",
        )

    return model


def _find_model_column(model: type, field_name: str) -> Any:
    """Return a mapped column only when it actually exists."""
    mapper = inspect(model)

    for column in mapper.columns:
        if column.key == field_name:
            return getattr(model, column.key)

    return None


def _validate_status_filter(model: type, value: str) -> Any:
    """
    Validate a status filter against the mapped status column.

    If the model has no status column, filtering is rejected.
    Enum-backed status values are validated against their allowed values.
    """
    status_column = _find_model_column(model, "status")

    if status_column is None:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="This resource does not support status filtering.",
        )

    column_type = inspect(model).columns["status"].type

    if isinstance(column_type, SQLAlchemyEnum):
        enum_class = getattr(column_type, "enum_class", None)

        if enum_class is not None:
            allowed_values = {
                str(getattr(member, "value", member)).lower()
                for member in enum_class
            }
            allowed_names = {
                member.name.lower() for member in enum_class
            }

            normalized = value.strip().lower()

            if normalized not in allowed_values | allowed_names:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    detail="Invalid status filter.",
                )

            for member in enum_class:
                if (
                    str(getattr(member, "value", member)).lower()
                    == normalized
                    or member.name.lower() == normalized
                ):
                    return member

    return value.strip()


def _get_resource_by_id(
    db: Session,
    model: type,
    resource_id: UUID,
) -> Any:
    """Retrieve a single resource by its mapped primary key."""
    primary_keys = inspect(model).primary_key

    if len(primary_keys) != 1:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="The resource has an unsupported primary-key configuration.",
        )

    primary_key = getattr(model, primary_keys[0].key)
    instance = db.scalar(
        select(model).where(primary_key == resource_id)
    )

    if instance is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Resource not found.",
        )

    return instance


# ---------------------------------------------------------------------
# Administrative dashboard
# ---------------------------------------------------------------------

@router.get(
    "/dashboard",
    summary="Get administrative dashboard statistics",
)
def get_dashboard(
    admin: Any = Depends(get_current_admin),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """
    Return high-level operational counts.

    These counts describe records in the database, not necessarily active
    or currently bookable services.
    """
    try:
        return {
            "generated_at": datetime.now().astimezone().isoformat(),
            "generated_by": str(getattr(admin, "id", "")),
            "totals": {
                "users": _model_count(db, User),
                "transport_companies": _model_count(
                    db, TransportCompany
                ),
                "vehicles": _model_count(db, Vehicle),
                "routes": _model_count(db, Route),
                "trips": _model_count(db, Trip),
            },
        }

    except SQLAlchemyError as exc:
        logger.exception("Failed to load the management dashboard.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to load dashboard statistics.",
        ) from exc


# ---------------------------------------------------------------------
# Generic paginated resource listing
# ---------------------------------------------------------------------

@router.get(
    "/resources/{resource}",
    summary="List a management resource",
)
def list_resource(
    resource: str,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(
        default=DEFAULT_PAGE_SIZE,
        ge=1,
        le=MAX_PAGE_SIZE,
    ),
    status_filter: str | None = Query(
        default=None,
        alias="status",
        min_length=1,
        max_length=40,
    ),
    admin: Any = Depends(get_current_admin),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """
    List users, companies, vehicles, routes, or trips.

    Only resource names in RESOURCE_MODELS are accepted.
    """
    model = _resource_model(resource)

    try:
        statement = select(model)
        count_statement = (
            select(func.count()).select_from(model)
        )

        if status_filter is not None:
            normalized_status = _validate_status_filter(
                model,
                status_filter,
            )
            status_column = _find_model_column(model, "status")

            statement = statement.where(
                status_column == normalized_status
            )
            count_statement = count_statement.where(
                status_column == normalized_status
            )

        primary_keys = inspect(model).primary_key

        if len(primary_keys) == 1:
            primary_key = getattr(model, primary_keys[0].key)
            statement = statement.order_by(primary_key.desc())

        total = int(db.scalar(count_statement) or 0)

        records = list(
            db.scalars(
                statement
                .offset((page - 1) * page_size)
                .limit(page_size)
            ).all()
        )

        return {
            "resource": resource,
            "items": [
                _serialize_model(record) for record in records
            ],
            "pagination": {
                "page": page,
                "page_size": page_size,
                "total_items": total,
                "total_pages": (
                    (total + page_size - 1) // page_size
                ),
            },
        }

    except HTTPException:
        raise

    except SQLAlchemyError as exc:
        logger.exception(
            "Failed to list management resource '%s'.",
            resource,
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve management records.",
        ) from exc


# ---------------------------------------------------------------------
# Individual resource details
# ---------------------------------------------------------------------

@router.get(
    "/resources/{resource}/{resource_id}",
    summary="Get a management resource by ID",
)
def get_resource(
    resource: str,
    resource_id: UUID,
    admin: Any = Depends(get_current_admin),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Retrieve a single user, company, vehicle, route, or trip."""
    model = _resource_model(resource)

    try:
        record = _get_resource_by_id(
            db,
            model,
            resource_id,
        )

        return {
            "resource": resource,
            "item": _serialize_model(record),
        }

    except HTTPException:
        raise

    except SQLAlchemyError as exc:
        logger.exception(
            "Failed to retrieve resource '%s' with ID %s.",
            resource,
            resource_id,
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve the management record.",
        ) from exc


# ---------------------------------------------------------------------
# Audit log
# ---------------------------------------------------------------------

@router.get(
    "/audit-logs",
    summary="Review administrative audit logs",
)
def list_audit_logs(
    page: int = Query(default=1, ge=1),
    page_size: int = Query(
        default=DEFAULT_PAGE_SIZE,
        ge=1,
        le=MAX_PAGE_SIZE,
    ),
    admin: Any = Depends(get_current_admin),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """
    Return paginated audit-log records.

    Only mapped AuditLog columns are returned, with sensitive column
    names excluded by the common serializer.
    """
    try:
        total = _model_count(db, AuditLog)

        primary_keys = inspect(AuditLog).primary_key
        statement = select(AuditLog)

        if len(primary_keys) == 1:
            primary_key = getattr(
                AuditLog,
                primary_keys[0].key,
            )
            statement = statement.order_by(primary_key.desc())

        records = list(
            db.scalars(
                statement
                .offset((page - 1) * page_size)
                .limit(page_size)
            ).all()
        )

        return {
            "items": [
                _serialize_model(record) for record in records
            ],
            "pagination": {
                "page": page,
                "page_size": page_size,
                "total_items": total,
                "total_pages": (
                    (total + page_size - 1) // page_size
                ),
            },
        }

    except SQLAlchemyError as exc:
        logger.exception("Failed to retrieve audit logs.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve audit logs.",
        ) from exc
