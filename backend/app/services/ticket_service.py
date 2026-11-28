
"""
SmartTrip Ethiopia — Electronic Ticket Service.

Responsibilities:
- Issue electronic tickets for confirmed bookings.
- Generate unique ticket numbers and secure QR verification tokens.
- Retrieve tickets belonging to the authenticated passenger.
- Validate tickets before boarding.
- Mark valid tickets as used without allowing duplicate boarding.

This service does not generate QR images. The mobile application can
render a QR code from the ticket's verification token or verification URL.
"""

from __future__ import annotations

import hashlib
import secrets
import string
from datetime import datetime, timezone
from typing import Any
import uuid
from uuid import UUID

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.models import Booking, BookingSeat, Ticket, Trip


# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

TICKET_PREFIX = "ST"
TICKET_RANDOM_LENGTH = 12
QR_TOKEN_BYTES = 32


# ---------------------------------------------------------------------------
# General helpers
# ---------------------------------------------------------------------------

def _now() -> datetime:
    """Return current UTC time as timezone-naive datetime for DateTime columns."""
    return datetime.now(timezone.utc).replace(tzinfo=None)


def _read(obj: Any, *names: str) -> Any:
    """Read the first available attribute from an ORM object."""
    for name in names:
        if hasattr(obj, name):
            return getattr(obj, name)
    return None


def _enum_value(value: Any) -> str | None:
    """Return an enum's stored value, or a normalized string."""
    if value is None:
        return None

    raw = getattr(value, "value", value)
    return str(raw).strip().lower()


def _http_error(
    code: int,
    detail: str,
) -> HTTPException:
    return HTTPException(status_code=code, detail=detail)


def _not_found(detail: str = "Ticket not found.") -> HTTPException:
    return _http_error(status.HTTP_404_NOT_FOUND, detail)


def _conflict(detail: str) -> HTTPException:
    return _http_error(status.HTTP_409_CONFLICT, detail)


def _database_error() -> HTTPException:
    return _http_error(
        status.HTTP_500_INTERNAL_SERVER_ERROR,
        "The ticket operation could not be completed.",
    )


def _new_ticket_number() -> str:
    """Generate a hard-to-guess public ticket number."""
    alphabet = string.ascii_uppercase + string.digits
    suffix = "".join(
        secrets.choice(alphabet)
        for _ in range(TICKET_RANDOM_LENGTH)
    )
    return f"{TICKET_PREFIX}-{suffix}"


def _new_qr_token() -> str:
    """
    Generate a cryptographically secure QR verification token.

    Store only its SHA-256 digest in the database when the model supports
    a dedicated digest column. Never log the raw token.
    """
    return secrets.token_urlsafe(QR_TOKEN_BYTES)


def _token_digest(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def _booking_status(booking: Booking) -> str | None:
    return _enum_value(
        _read(booking, "booking_status", "status")
    )


def _ticket_status(ticket: Ticket) -> str | None:
    return _enum_value(
        _read(ticket, "ticket_status", "status")
    )


def _booking_id(ticket: Ticket) -> Any:
    return _read(ticket, "booking_id")


def _ticket_number(ticket: Ticket) -> str | None:
    value = _read(ticket, "ticket_number", "ticket_code", "number")
    return str(value) if value is not None else None


def _ticket_expired(ticket: Ticket) -> bool:
    expires_at = _read(ticket, "expires_at")

    if expires_at is None:
        return False

    # PostgreSQL commonly returns timezone-aware timestamps. Handle a
    # naive timestamp defensively, treating it as UTC.
    if expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=timezone.utc)

    return expires_at <= _now()


def _flush_or_rollback(db: Session) -> None:
    """Flush changes and safely translate database exceptions."""
    try:
        db.flush()
    except IntegrityError as exc:
        db.rollback()
        raise _conflict(
            "A duplicate ticket or conflicting database record was detected."
        ) from exc
    except SQLAlchemyError as exc:
        db.rollback()
        raise _database_error() from exc


# ---------------------------------------------------------------------------
# Booking and ownership helpers
# ---------------------------------------------------------------------------

def _get_booking(
    db: Session,
    booking_id: UUID | str,
    *,
    lock: bool = False,
) -> Booking:
    try:
        query = select(Booking).where(Booking.id == booking_id)

        if lock:
            query = query.with_for_update()

        booking = db.scalar(query)
    except SQLAlchemyError as exc:
        raise _database_error() from exc

    if booking is None:
        raise _not_found("Booking not found.")

    return booking


def _ensure_booking_can_receive_ticket(booking: Booking) -> None:
    current_status = _booking_status(booking)

    if current_status != "confirmed":
        raise _conflict(
            "An electronic ticket can only be issued for a confirmed booking."
        )

    if _read(booking, "cancelled_at") is not None:
        raise _conflict("A cancelled booking cannot receive a ticket.")


def _get_ticket_for_user(
    db: Session,
    ticket_id: UUID | str,
    user_id: UUID | str,
    *,
    lock: bool = False,
) -> Ticket:
    try:
        query = (
            select(Ticket)
            .join(Booking, Ticket.booking_id == Booking.id)
            .where(
                Ticket.id == ticket_id,
                Booking.user_id == user_id,
            )
        )

        if lock:
            query = query.with_for_update(of=Ticket)

        ticket = db.scalar(query)
    except SQLAlchemyError as exc:
        raise _database_error() from exc

    if ticket is None:
        # Avoid revealing whether another passenger owns the ticket.
        raise _not_found()

    return ticket


# ---------------------------------------------------------------------------
# Ticket issuance
# ---------------------------------------------------------------------------

def issue_ticket(
    db: Session,
    booking_id: UUID | str,
    *,
    commit: bool = True,
) -> Ticket:
    """
    Issue one electronic ticket for a confirmed booking.

    Idempotent behavior:
    If a ticket already exists for the booking, return that ticket rather
    than creating another one.

    IMPORTANT:
    This implementation assumes the database permits one Ticket per
    booking. If your schema supports one ticket per booking seat, adapt
    the uniqueness check to booking-seat granularity.
    """
    booking = _get_booking(db, booking_id, lock=True)
    _ensure_booking_can_receive_ticket(booking)

    try:
        existing_ticket = db.scalar(
            select(Ticket)
            .where(Ticket.booking_id == booking.id)
            .with_for_update()
        )

        if existing_ticket is not None:
            return existing_ticket

        trip_id = _read(booking, "trip_id")
        if trip_id is None:
            raise _conflict("The booking has no associated trip.")

        trip = db.get(Trip, trip_id)
        if trip is None:
            raise _conflict("The trip associated with this booking was not found.")

        ticket_number = _new_ticket_number()
        qr_token = _new_qr_token()

        # Model field names can differ between schema versions. Only assign
        # fields that actually exist on the mapped Ticket model.
        booking_seat = db.scalar(select(BookingSeat).where(BookingSeat.booking_id == booking.id).order_by(BookingSeat.created_at.asc(), BookingSeat.id.asc()))
        if booking_seat is None:
            raise _conflict("The booking has no assigned seat.")
        raw_expires = _read(trip, "arrival_time", "scheduled_arrival")
        if isinstance(raw_expires, datetime) and raw_expires.tzinfo is not None:
            raw_expires = raw_expires.replace(tzinfo=None)
        ticket_fields = {
            "id": uuid.uuid4(),
            "booking_id": booking.id,
            "booking_seat_id": booking_seat.id,
            "ticket_number": ticket_number,
            "ticket_code": ticket_number,
            "status": "valid",
            "ticket_status": "valid",
            "issued_at": _now(),
            "created_at": _now(),
            "qr_token": qr_token,
            "qr_token_hash": _token_digest(qr_token),
            "verification_token_hash": _token_digest(qr_token),
            "trip_id": trip.id,
            "expires_at": raw_expires,
        }

        allowed_fields = {
            column.key
            for column in Ticket.__table__.columns
        }

        constructor_values = {
            key: value
            for key, value in ticket_fields.items()
            if key in allowed_fields and value is not None
        }

        ticket = Ticket(**constructor_values)
        db.add(ticket)

        _flush_or_rollback(db)

        if commit:
            db.commit()
            db.refresh(ticket)

        return ticket

    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        raise _database_error() from exc


def issue_tickets_for_confirmed_booking(
    db: Session,
    booking_id: UUID | str,
) -> list[Ticket]:
    """
    Issue tickets for a confirmed booking.

    Current implementation issues one ticket per booking. Use this function
    as the service entry point called after successful payment verification.
    """
    ticket = issue_ticket(db, booking_id, commit=False)

    try:
        db.commit()
        db.refresh(ticket)
        return [ticket]
    except SQLAlchemyError as exc:
        db.rollback()
        raise _database_error() from exc


# ---------------------------------------------------------------------------
# Ticket retrieval
# ---------------------------------------------------------------------------

def get_ticket(
    db: Session,
    ticket_id: UUID | str,
    user_id: UUID | str,
) -> Ticket:
    """Retrieve one ticket owned by the authenticated passenger."""
    return _get_ticket_for_user(db, ticket_id, user_id)


def list_tickets_for_user(
    db: Session,
    user_id: UUID | str,
    *,
    limit: int = 50,
    offset: int = 0,
) -> list[Ticket]:
    """List a passenger's tickets, newest first."""
    limit = max(1, min(limit, 100))
    offset = max(0, offset)

    try:
        query = (
            select(Ticket)
            .join(Booking, Ticket.booking_id == Booking.id)
            .where(Booking.user_id == user_id)
            .order_by(Ticket.created_at.desc(), Ticket.id.desc())
            .limit(limit)
            .offset(offset)
        )
        return list(db.scalars(query).all())
    except SQLAlchemyError as exc:
        raise _database_error() from exc


def get_ticket_by_number(
    db: Session,
    ticket_number: str,
) -> Ticket:
    """Find a ticket by its public ticket number."""
    ticket_number = ticket_number.strip().upper()

    if not ticket_number:
        raise _http_error(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "A ticket number is required.",
        )

    ticket_number_column = getattr(Ticket, "ticket_number", None)

    if ticket_number_column is None:
        ticket_number_column = getattr(Ticket, "ticket_code", None)

    if ticket_number_column is None:
        raise _http_error(
            status.HTTP_501_NOT_IMPLEMENTED,
            "The Ticket model does not define a ticket-number field.",
        )

    try:
        ticket = db.scalar(
            select(Ticket).where(ticket_number_column == ticket_number)
        )
    except SQLAlchemyError as exc:
        raise _database_error() from exc

    if ticket is None:
        raise _not_found()

    return ticket


# ---------------------------------------------------------------------------
# Ticket validation and boarding
# ---------------------------------------------------------------------------

def validate_ticket(
    db: Session,
    ticket_number: str,
) -> dict[str, Any]:
    """
    Check whether a ticket is valid for boarding.

    This function is intended for an authenticated operator or authorized
    boarding staff member. Enforce that role in the API router.
    """
    ticket = get_ticket_by_number(db, ticket_number)
    current_status = _ticket_status(ticket)

    if current_status != "valid":
        return {
            "valid": False,
            "reason": f"Ticket status is {current_status or 'unknown'}.",
            "ticket_number": _ticket_number(ticket),
        }

    if _ticket_expired(ticket):
        return {
            "valid": False,
            "reason": "Ticket has expired.",
            "ticket_number": _ticket_number(ticket),
        }

    booking = _get_booking(db, _booking_id(ticket))

    if _booking_status(booking) != "confirmed":
        return {
            "valid": False,
            "reason": "The associated booking is not confirmed.",
            "ticket_number": _ticket_number(ticket),
        }

    return {
        "valid": True,
        "reason": "Ticket is valid for boarding.",
        "ticket_number": _ticket_number(ticket),
        "booking_id": str(booking.id),
        "trip_id": str(_read(booking, "trip_id")),
    }


def mark_ticket_used(
    db: Session,
    ticket_id: UUID | str,
    *,
    operator_user_id: UUID | str,
) -> Ticket:
    """
    Atomically mark a ticket as used.

    Call only after an authenticated operator has scanned and validated
    the ticket. The router must enforce operator/admin permissions.
    """
    try:
        ticket = db.scalar(
            select(Ticket)
            .where(Ticket.id == ticket_id)
            .with_for_update()
        )

        if ticket is None:
            raise _not_found()

        if _ticket_status(ticket) != "valid":
            raise _conflict(
                "This ticket is not valid or has already been used."
            )

        if _ticket_expired(ticket):
            raise _conflict("This ticket has expired.")

        booking = _get_booking(db, _booking_id(ticket), lock=True)
        _ensure_booking_can_receive_ticket(booking)

        # Assign only fields supported by the actual model.
        if hasattr(ticket, "ticket_status"):
            ticket.ticket_status = "used"
        elif hasattr(ticket, "status"):
            ticket.status = "used"
        else:
            raise _http_error(
                status.HTTP_501_NOT_IMPLEMENTED,
                "The Ticket model has no status field.",
            )

        if hasattr(ticket, "used_at"):
            ticket.used_at = _now()

        # Audit the operator only if the schema has an appropriate column.
        if hasattr(ticket, "used_by_user_id"):
            ticket.used_by_user_id = operator_user_id

        db.add(ticket)
        db.commit()
        db.refresh(ticket)
        return ticket

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        raise _database_error() from exc
