
"""
SmartTrip Ethiopia — Notification API
File: backend/app/api/notifications.py

Features:
- Authenticated, user-specific notification access
- Pagination and filtering
- Unread notification count
- Mark one notification as read
- Mark all notifications as read
- Archive notifications
- Dynamic model-field detection
- Row-level locking for updates
- Safe serialization and consistent error handling

This module does not create, drop, or modify database tables.
"""

from __future__ import annotations

import logging
from datetime import datetime, timezone
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy import func, inspect as sa_inspect
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import get_current_user
from app.models import Notification


logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/notifications",
    tags=["Notifications"],
)


# ---------------------------------------------------------------------------
# Model metadata helpers
# ---------------------------------------------------------------------------

def _mapped_columns(model: type) -> dict[str, Any]:
    """Return mapped SQLAlchemy columns by attribute name."""
    try:
        mapper = sa_inspect(model)
        return {
            prop.key: getattr(model, prop.key)
            for prop in mapper.column_attrs
        }
    except Exception as exc:
        logger.exception("Unable to inspect notification model")
        raise RuntimeError(
            "The Notification model is not a valid SQLAlchemy mapped model."
        ) from exc


def _column_name(
    columns: dict[str, Any],
    candidates: tuple[str, ...],
) -> str | None:
    """Find the first existing column from a list of candidates."""
    for candidate in candidates:
        if candidate in columns:
            return candidate
    return None


def _required_column(
    columns: dict[str, Any],
    candidates: tuple[str, ...],
    purpose: str,
) -> str:
    name = _column_name(columns, candidates)

    if name is None:
        logger.error(
            "Notification model has no column for %s. Available: %s",
            purpose,
            ", ".join(columns.keys()) or "(none)",
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=(
                f"Notification configuration error: missing {purpose} field. "
                "Check the Notification model."
            ),
        )

    return name


def _get_primary_key(columns: dict[str, Any]) -> str:
    """Resolve the notification primary key from SQLAlchemy metadata."""
    try:
        mapper = sa_inspect(Notification)
        primary_keys = list(mapper.primary_key)

        if not primary_keys:
            raise RuntimeError("Notification model has no primary key.")

        key = primary_keys[0].key

        if key not in columns:
            raise RuntimeError(
                f"Notification primary key '{key}' is not mapped."
            )

        return key

    except Exception as exc:
        logger.exception("Could not resolve Notification primary key")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Notification model configuration is invalid.",
        ) from exc


def _enum_value(column: Any, requested: str) -> Any:
    """Convert a string to the Python Enum member when applicable."""
    try:
        column_type = column.property.columns[0].type
        enum_class = getattr(column_type, "enum_class", None)

        if enum_class is None:
            return requested

        for member in enum_class:
            if (
                str(member.value).lower() == requested.lower()
                or member.name.lower() == requested.lower()
            ):
                return member

        return requested

    except Exception:
        return requested


def _user_id(current_user: Any) -> Any:
    """Resolve the authenticated user's ID."""
    for field in ("id", "user_id", "uuid"):
        value = getattr(current_user, field, None)
        if value is not None:
            return value

    raise HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="The authenticated account has no usable user ID.",
    )


def _owner_column(columns: dict[str, Any]) -> str:
    return _required_column(
        columns,
        ("user_id", "recipient_id", "owner_id", "receiver_id"),
        "notification ownership",
    )


def _status_column(columns: dict[str, Any]) -> str | None:
    return _column_name(columns, ("status", "notification_status", "state"))


def _read_boolean_column(columns: dict[str, Any]) -> str | None:
    return _column_name(columns, ("is_read", "read"))


def _archive_boolean_column(columns: dict[str, Any]) -> str | None:
    return _column_name(columns, ("is_archived", "archived"))


def _timestamp_column(
    columns: dict[str, Any],
    candidates: tuple[str, ...],
) -> str | None:
    return _column_name(columns, candidates)


def _now_utc() -> datetime:
    return datetime.now(timezone.utc)


def _convert_primary_key(value: str, column: Any) -> Any:
    """Convert a path ID to the mapped primary-key Python type."""
    try:
        python_type = column.property.columns[0].type.python_type

        if python_type is UUID:
            return UUID(value)

        if python_type is int:
            return int(value)

        if python_type is str:
            return value

        return python_type(value)

    except (ValueError, TypeError, AttributeError, OverflowError) as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Invalid notification ID.",
        ) from exc


# ---------------------------------------------------------------------------
# Notification serialization
# ---------------------------------------------------------------------------

_SENSITIVE_FIELDS = {
    "password",
    "password_hash",
    "secret",
    "token",
    "access_token",
    "refresh_token",
    "qr_token_hash",
}


def _json_value(value: Any) -> Any:
    if isinstance(value, datetime):
        return value.isoformat()

    if isinstance(value, UUID):
        return str(value)

    if hasattr(value, "value"):
        return value.value

    if isinstance(value, (str, int, float, bool)) or value is None:
        return value

    return str(value)


def _serialize_notification(notification: Any) -> dict[str, Any]:
    """Serialize mapped columns without exposing sensitive fields."""
    columns = _mapped_columns(Notification)
    result: dict[str, Any] = {}

    for name in columns:
        if name.lower() in _SENSITIVE_FIELDS:
            continue

        try:
            result[name] = _json_value(getattr(notification, name, None))
        except Exception:
            logger.debug(
                "Could not serialize notification field '%s'",
                name,
                exc_info=True,
            )

    return result


# ---------------------------------------------------------------------------
# Query helpers
# ---------------------------------------------------------------------------

def _owned_query(db: Session, current_user: Any):
    """Build a query restricted to the authenticated user's notifications."""
    columns = _mapped_columns(Notification)
    owner_name = _owner_column(columns)
    owner_field = getattr(Notification, owner_name)

    return db.query(Notification).filter(
        owner_field == _user_id(current_user)
    )


def _get_owned_notification(
    db: Session,
    current_user: Any,
    notification_id: str,
    *,
    for_update: bool = False,
):
    """Fetch a notification only if it belongs to the current user."""
    columns = _mapped_columns(Notification)
    pk_name = _get_primary_key(columns)
    pk_column = getattr(Notification, pk_name)
    converted_id = _convert_primary_key(notification_id, pk_column)

    query = _owned_query(db, current_user).filter(
        pk_column == converted_id
    )

    if for_update:
        query = query.with_for_update()

    notification = query.first()

    if notification is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Notification not found.",
        )

    return notification


def _apply_read_state(notification: Any) -> bool:
    """Mark a notification as read using supported model fields."""
    columns = _mapped_columns(Notification)
    changed = False
    now = _now_utc()

    state_name = _status_column(columns)

    if state_name:
        try:
            setattr(
                notification,
                state_name,
                _enum_value(columns[state_name], "read"),
            )
            changed = True
        except (ValueError, TypeError):
            logger.warning("Could not set notification state to read.")

    read_flag = _read_boolean_column(columns)

    if read_flag:
        setattr(notification, read_flag, True)
        changed = True

    read_time = _timestamp_column(columns, ("read_at", "seen_at"))

    if read_time:
        setattr(notification, read_time, now)
        changed = True

    return changed


def _apply_archive_state(notification: Any) -> bool:
    """Archive a notification using supported model fields."""
    columns = _mapped_columns(Notification)
    changed = False

    state_name = _status_column(columns)

    if state_name:
        try:
            setattr(
                notification,
                state_name,
                _enum_value(columns[state_name], "archived"),
            )
            changed = True
        except (ValueError, TypeError):
            logger.warning("Could not set notification state to archived.")

    archive_flag = _archive_boolean_column(columns)

    if archive_flag:
        setattr(notification, archive_flag, True)
        changed = True

    archive_time = _timestamp_column(columns, ("archived_at",))

    if archive_time:
        setattr(notification, archive_time, _now_utc())
        changed = True

    return changed


# ---------------------------------------------------------------------------
# API endpoints
# ---------------------------------------------------------------------------

@router.get("/health", summary="Check notification API availability")
def notification_health() -> dict[str, str]:
    return {
        "service": "SmartTrip Ethiopia Notifications API",
        "status": "available",
    }


@router.get("", summary="List my notifications", response_model=None)
def list_notifications(
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=100),
    status_filter: str | None = Query(
        None,
        alias="status",
        description="Filter by unread, read, or archived.",
    ),
    include_archived: bool = Query(False),
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    """List notifications belonging to the authenticated user."""
    try:
        columns = _mapped_columns(Notification)
        query = _owned_query(db, current_user)

        state_name = _status_column(columns)
        read_flag = _read_boolean_column(columns)
        archive_flag = _archive_boolean_column(columns)

        if status_filter:
            normalized = status_filter.strip().lower()

            if normalized not in {"unread", "read", "archived"}:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    detail="Status must be unread, read, or archived.",
                )

            if normalized == "archived" and archive_flag:
                query = query.filter(
                    getattr(Notification, archive_flag).is_(True)
                )
            elif state_name:
                query = query.filter(
                    getattr(Notification, state_name)
                    == _enum_value(columns[state_name], normalized)
                )
            elif normalized in {"read", "unread"} and read_flag:
                query = query.filter(
                    getattr(Notification, read_flag).is_(
                        normalized == "read"
                    )
                )
            else:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="The Notification model does not support this filter.",
                )

        elif not include_archived:
            if archive_flag:
                query = query.filter(
                    getattr(Notification, archive_flag).is_not(True)
                )
            elif state_name:
                query = query.filter(
                    getattr(Notification, state_name)
                    != _enum_value(columns[state_name], "archived")
                )

        pk_name = _get_primary_key(columns)
        pk_column = getattr(Notification, pk_name)

        total = query.count()
        items = (
            query.order_by(pk_column.desc())
            .offset((page - 1) * page_size)
            .limit(page_size)
            .all()
        )

        return {
            "items": [_serialize_notification(item) for item in items],
            "pagination": {
                "page": page,
                "page_size": page_size,
                "total_items": total,
                "total_pages": (
                    (total + page_size - 1) // page_size if total else 0
                ),
            },
        }

    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error listing notifications")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not retrieve notifications.",
        ) from exc


@router.get("/unread-count", summary="Get my unread notification count")
def unread_notification_count(
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    """Count unread notifications belonging to the current user."""
    try:
        columns = _mapped_columns(Notification)
        query = _owned_query(db, current_user)

        read_flag = _read_boolean_column(columns)
        state_name = _status_column(columns)

        if read_flag:
            query = query.filter(
                getattr(Notification, read_flag).is_(False)
            )
        elif state_name:
            query = query.filter(
                getattr(Notification, state_name)
                == _enum_value(columns[state_name], "unread")
            )
        else:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="No supported unread-state field exists.",
            )

        count = query.with_entities(func.count()).scalar() or 0
        return {"unread_count": int(count)}

    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error counting notifications")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not count unread notifications.",
        ) from exc


@router.post(
    "/{notification_id}/read",
    summary="Mark one notification as read",
)
def mark_notification_read(
    notification_id: str,
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    """Mark one owned notification as read."""
    try:
        notification = _get_owned_notification(
            db, current_user, notification_id, for_update=True
        )

        if not _apply_read_state(notification):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="No supported read-state fields exist.",
            )

        db.commit()
        db.refresh(notification)

        return {
            "message": "Notification marked as read.",
            "notification": _serialize_notification(notification),
        }

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error marking notification as read")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not update notification.",
        ) from exc


@router.post("/read-all", summary="Mark all my notifications as read")
def mark_all_notifications_read(
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    """Mark all unread notifications belonging to the current user as read."""
    try:
        columns = _mapped_columns(Notification)
        query = _owned_query(db, current_user)

        read_flag = _read_boolean_column(columns)
        state_name = _status_column(columns)

        if read_flag:
            query = query.filter(
                getattr(Notification, read_flag).is_(False)
            )
        elif state_name:
            query = query.filter(
                getattr(Notification, state_name)
                == _enum_value(columns[state_name], "unread")
            )
        else:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="No supported unread-state field exists.",
            )

        notifications = query.with_for_update().all()
        updated_count = 0

        for notification in notifications:
            if _apply_read_state(notification):
                updated_count += 1

        db.commit()

        return {
            "message": "Unread notifications marked as read.",
            "updated_count": updated_count,
        }

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error marking all notifications as read")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not update notifications.",
        ) from exc


@router.post(
    "/{notification_id}/archive",
    summary="Archive one notification",
)
def archive_notification(
    notification_id: str,
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    """Archive a notification owned by the authenticated user."""
    try:
        notification = _get_owned_notification(
            db, current_user, notification_id, for_update=True
        )

        if not _apply_archive_state(notification):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="No supported archive-state fields exist.",
            )

        db.commit()
        db.refresh(notification)

        return {
            "message": "Notification archived.",
            "notification": _serialize_notification(notification),
        }

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error archiving notification")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not archive notification.",
        ) from exc
