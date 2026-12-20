"""
SmartTrip Ethiopia
Ticket Management API
=====================

Features
--------
1. Authenticated passenger ticket listing.
2. Ticket retrieval by ID and ticket number.
3. Passenger ownership enforcement.
4. Role-based boarding validation & QR payload support.
5. Ticket expiry and duplicate-use prevention.
6. Safe response serialization.
7. Pagination and status filtering.
8. Transaction rollback on database errors.
9. Database row locking during ticket validation.
10. Structured logging and consistent HTTP errors.

Important
---------
Uses the existing database, ORM models, and authentication dependency.
Does not create tables or modify the database schema.
"""

from __future__ import annotations

import json
import logging
import uuid
from datetime import datetime, timezone
from enum import Enum
from math import ceil
from typing import Any
from uuid import UUID

from fastapi import (
    APIRouter,
    Depends,
    HTTPException,
    Path,
    Query,
    status,
)
from pydantic import BaseModel, ConfigDict, Field, model_validator
from sqlalchemy import func, or_, select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.api.auth import get_current_user
from app.database import get_db
from app.models import Booking, Ticket, User


# ============================================================================
# Router configuration
# ============================================================================

logger = logging.getLogger("smarttrip.tickets")

router = APIRouter(
    prefix="/tickets",
    tags=["Tickets"],
)


# ============================================================================
# Constants
# ============================================================================

STAFF_ROLES = frozenset({"admin", "operator", "driver"})

ALLOWED_TICKET_STATUSES = frozenset(
    {"valid", "used", "cancelled", "expired"}
)


# ============================================================================
# Pydantic response and request schemas
# ============================================================================

class TicketResponse(BaseModel):
    """Public ticket representation without private QR token hashes."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    booking_id: UUID
    booking_seat_id: UUID | None = None
    ticket_number: str
    status: str
    issued_at: datetime | None = None
    used_at: datetime | None = None
    expires_at: datetime | None = None
    created_at: datetime | None = None


class TicketListResponse(BaseModel):
    """Paginated collection of passenger tickets."""

    items: list[TicketResponse]
    page: int
    page_size: int
    total: int
    pages: int


class TicketValidationRequest(BaseModel):
    """
    Ticket identifier or scanned QR payload submitted for boarding validation.

    Supports:
    - ticket_id / ticket_number directly
    - qr_payload formatted as 'SMARTTRIP|REF:...|BOOKING:...|TX:...' or JSON
    - optional booking_id / booking_reference / booking_seat_id / tx_ref hints
    """

    model_config = ConfigDict(str_strip_whitespace=True)

    ticket_id: str | None = Field(default=None, max_length=120)
    ticket_number: str | None = Field(default=None, max_length=120)
    qr_payload: str | None = Field(default=None, max_length=500)
    booking_id: str | int | None = Field(default=None)
    booking_reference: str | None = Field(default=None, max_length=120)
    booking_seat_id: str | None = Field(default=None, max_length=120)
    tx_ref: str | None = Field(default=None, max_length=160)

    @model_validator(mode="after")
    def _ensure_identifier(self) -> "TicketValidationRequest":
        if not any(
            [
                bool((self.ticket_id or "").strip()),
                bool((self.ticket_number or "").strip()),
                bool((self.qr_payload or "").strip()),
                self.booking_id is not None and str(self.booking_id).strip() != "",
                bool((self.booking_reference or "").strip()),
                bool((self.booking_seat_id or "").strip()),
                bool((self.tx_ref or "").strip()),
            ]
        ):
            raise ValueError(
                "Provide ticket_id, ticket_number, qr_payload, booking_id, booking_reference, booking_seat_id, or tx_ref."
            )
        return self


class TicketValidationResponse(BaseModel):
    """Result of a ticket boarding validation attempt."""

    valid: bool
    message: str
    ticket_id: UUID | None = None
    ticket_number: str | None = None
    ticket_status: str | None = None
    journey_status: str | None = None
    validated_at: datetime | None = None


# ============================================================================
# Shared helper functions
# ============================================================================

def _value_as_string(value: Any) -> str:
    """Normalize strings and enum values for comparisons."""

    if value is None:
        return ""

    if isinstance(value, Enum):
        value = value.value

    return str(value).strip().lower()


def _current_user_id(user: User) -> Any:
    """Return the authenticated user's database ID."""

    user_id = getattr(user, "id", None)

    if user_id is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="A valid authenticated user is required.",
        )

    return user_id


def _current_user_role(user: User) -> str:
    """Return the authenticated user's normalized role."""

    return _value_as_string(getattr(user, "role", None))


def _parse_qr_payload(qr_payload: str | None) -> dict[str, str]:
    """Parse JSON or pipe-delimited SMARTTRIP QR payloads into uppercase keys."""

    parsed: dict[str, str] = {}
    if not qr_payload:
        return parsed

    raw = qr_payload.strip()
    if not raw:
        return parsed

    if raw.startswith("{"):
        try:
            obj = json.loads(raw)
            if isinstance(obj, dict):
                for key, val in obj.items():
                    if val is not None and str(val).strip():
                        parsed[str(key).strip().upper()] = str(val).strip()
                if "TICKET_NUMBER" in parsed and "REF" not in parsed:
                    parsed["REF"] = parsed["TICKET_NUMBER"]
                if "BOOKING_ID" in parsed and "BOOKING" not in parsed:
                    parsed["BOOKING"] = parsed["BOOKING_ID"]
                return parsed
        except (ValueError, TypeError):
            return parsed

    parts = [part.strip() for part in raw.split("|") if part.strip()]
    if not parts or parts[0].upper() != "SMARTTRIP":
        return parsed

    for part in parts[1:]:
        if ":" in part:
            key, val = part.split(":", 1)
            clean_key = key.strip().upper()
            clean_val = val.strip()
            if clean_key and clean_val:
                parsed[clean_key] = clean_val

    return parsed


def _ticket_response(ticket: Ticket) -> TicketResponse:
    """
    Explicitly serialize public ticket fields.

    Never expose qr_token_hash or other internal ORM attributes.
    """

    return TicketResponse(
        id=ticket.id,
        booking_id=ticket.booking_id,
        booking_seat_id=getattr(ticket, "booking_seat_id", None),
        ticket_number=ticket.ticket_number,
        status=_value_as_string(ticket.status),
        issued_at=getattr(ticket, "issued_at", None),
        used_at=getattr(ticket, "used_at", None),
        expires_at=getattr(ticket, "expires_at", None),
        created_at=getattr(ticket, "created_at", None),
    )


def _get_ticket_or_404(
    db: Session,
    ticket_id: UUID,
) -> Ticket:
    """Retrieve a ticket or return a not-found response."""

    ticket = db.get(Ticket, ticket_id)

    if ticket is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Ticket not found.",
        )

    return ticket


def _get_booking_or_404(
    db: Session,
    booking_id: UUID,
) -> Booking:
    """Retrieve a ticket's booking without exposing internal details."""

    booking = db.get(Booking, booking_id)

    if booking is None:
        logger.error(
            "Ticket references a missing booking: booking_id=%s",
            booking_id,
        )
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Ticket not found.",
        )

    return booking


def _require_ticket_owner(
    db: Session,
    ticket: Ticket,
    user: User,
) -> Booking:
    """Verify that the authenticated user owns the ticket's booking."""

    booking = _get_booking_or_404(db, ticket.booking_id)

    if booking.user_id != _current_user_id(user):
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Ticket not found.",
        )

    return booking


def _now_for_timestamp(
    reference: datetime | None = None,
) -> datetime:
    """Return UTC now compatible with a naive or aware timestamp."""

    now = datetime.now(timezone.utc)

    if reference is not None and reference.tzinfo is None:
        return now.replace(tzinfo=None)

    return now


def _set_enum_compatible_value(
    current_value: Any,
    target_value: str,
) -> Any:
    """
    Preserve enum typing when updating an enum-backed status column.

    For string-backed columns, return the requested string.
    """

    if isinstance(current_value, Enum):
        try:
            return type(current_value)(target_value)
        except ValueError as exc:
            logger.exception(
                "Configured ticket status enum does not accept %r",
                target_value,
            )
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Ticket status configuration is invalid.",
            ) from exc

    return target_value


def _check_ticket_is_boardable(ticket: Ticket) -> None:
    """Reject used, cancelled, expired, or otherwise invalid tickets."""

    current_status = _value_as_string(ticket.status)

    if current_status not in ALLOWED_TICKET_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This ticket has an unsupported status.",
        )

    if current_status != "valid":
        messages = {
            "used": "This ticket has already been used.",
            "cancelled": "This ticket has been cancelled.",
            "expired": "This ticket has expired.",
        }

        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=messages.get(
                current_status,
                "This ticket is not valid for boarding.",
            ),
        )

    expiry = getattr(ticket, "expires_at", None)

    if expiry is not None and expiry <= _now_for_timestamp(expiry):
        raise HTTPException(
            status_code=status.HTTP_410_GONE,
            detail="This ticket has expired.",
        )


def _find_booking_id_by_reference(
    db: Session,
    booking_ref: str,
) -> Any | None:
    """Resolve booking ID from common reference column names."""

    clean_ref = booking_ref.strip().lower()
    if not clean_ref:
        return None

    ref_columns = [
        getattr(Booking, col_name)
        for col_name in ("booking_reference", "reference", "code")
        if hasattr(Booking, col_name)
    ]
    if not ref_columns:
        return None

    predicates = [func.lower(col) == clean_ref for col in ref_columns]
    stmt = (
        select(Booking.id)
        .where(or_(*predicates))
        .limit(1)
    )
    return db.scalars(stmt).first()


def _resolve_ticket_for_validation(
    db: Session,
    payload: TicketValidationRequest,
) -> Ticket | None:
    """Locate and lock a ticket by ticket_id, ticket_number, QR payload, or booking."""

    qr_fields = _parse_qr_payload(payload.qr_payload)

    raw_ticket_id = (
        (payload.ticket_id or "").strip()
        or qr_fields.get("TICKET_ID", "").strip()
    )
    if raw_ticket_id:
        try:
            parsed_tid = uuid.UUID(raw_ticket_id)
            t_stmt = (
                select(Ticket)
                .where(Ticket.id == parsed_tid)
                .with_for_update()
                .limit(1)
            )
            ticket = db.scalars(t_stmt).first()
            if ticket is not None:
                return ticket
        except ValueError:
            pass

    candidate_number = (
        (payload.ticket_number or "").strip()
        or qr_fields.get("REF", "").strip()
        or qr_fields.get("TICKET_NUMBER", "").strip()
    )
    if candidate_number:
        stmt = (
            select(Ticket)
            .where(func.lower(Ticket.ticket_number) == candidate_number.lower())
            .with_for_update()
            .limit(1)
        )
        ticket = db.scalars(stmt).first()
        if ticket is not None:
            return ticket

    raw_booking_id = (
        str(payload.booking_id).strip()
        if payload.booking_id is not None and str(payload.booking_id).strip() != ""
        else qr_fields.get("BOOKING", "").strip()
    )

    booking_ref = (
        (payload.booking_reference or "").strip()
        or qr_fields.get("BOOKING_REFERENCE", "").strip()
        or (
            candidate_number
            if candidate_number.upper().startswith("ST-")
            and not candidate_number.upper().startswith("ST-PAY-")
            else ""
        )
    )

    if not raw_booking_id and booking_ref:
        found_booking_id = _find_booking_id_by_reference(db, booking_ref)
        if found_booking_id is not None:
            raw_booking_id = str(found_booking_id)

    if raw_booking_id.isdigit():
        stmt = (
            select(Ticket)
            .where(Ticket.booking_id == int(raw_booking_id))
            .order_by(Ticket.id.desc())
            .with_for_update()
            .limit(1)
        )
        ticket = db.scalars(stmt).first()
        if ticket is not None:
            return ticket

    if raw_booking_id:
        try:
            parsed_uuid = uuid.UUID(raw_booking_id)
            order_col = getattr(Ticket, "created_at", Ticket.id)
            stmt = (
                select(Ticket)
                .where(Ticket.booking_id == parsed_uuid)
                .order_by(order_col.desc())
                .with_for_update()
                .limit(1)
            )
            ticket = db.scalars(stmt).first()
            if ticket is not None:
                return ticket
        except ValueError:
            pass

    raw_seat_id = (
        (payload.booking_seat_id or "").strip()
        or qr_fields.get("BOOKING_SEAT_ID", "").strip()
    )
    if raw_seat_id and hasattr(Ticket, "booking_seat_id"):
        try:
            parsed_sid = uuid.UUID(raw_seat_id)
            s_stmt = (
                select(Ticket)
                .where(Ticket.booking_seat_id == parsed_sid)
                .with_for_update()
                .limit(1)
            )
            ticket = db.scalars(s_stmt).first()
            if ticket is not None:
                return ticket
        except ValueError:
            pass

    raw_tx_ref = (
        (getattr(payload, "tx_ref", None) or "").strip()
        or qr_fields.get("TX", "").strip()
        or qr_fields.get("TX_REF", "").strip()
    )
    extra_code = (str(getattr(payload, 'code', '') or '').strip() or (str(getattr(payload, 'reference', '') or '').strip() or (payload.qr_payload or '').strip()))
    if extra_code:
        ext_stmt = select(Ticket).where(func.lower(Ticket.ticket_number) == extra_code.lower()).with_for_update().limit(1)
        ticket = db.scalars(ext_stmt).first()
        if ticket is not None:
            return ticket

    if raw_tx_ref:
        try:
            from app.models import Payment

            pay_ref_cols = [
                getattr(Payment, col_name)
                for col_name in ("tx_ref", "reference", "transaction_ref", "payment_reference")
                if hasattr(Payment, col_name)
            ]
            pay_booking_col = getattr(Payment, "booking_id", None)
            if pay_ref_cols and pay_booking_col is not None:
                p_stmt = (
                    select(pay_booking_col)
                    .where(or_(*(func.lower(col) == raw_tx_ref.lower() for col in pay_ref_cols)))
                    .limit(1)
                )
                pay_booking_id = db.scalars(p_stmt).first()
                if pay_booking_id is not None:
                    order_col = getattr(Ticket, "created_at", Ticket.id)
                    t_by_pay = (
                        select(Ticket)
                        .where(Ticket.booking_id == pay_booking_id)
                        .order_by(order_col.desc())
                        .with_for_update()
                        .limit(1)
                    )
                    ticket = db.scalars(t_by_pay).first()
                    if ticket is not None:
                        return ticket
        except Exception:
            pass

    _cands = [v.strip() for v in [raw_ticket_id, candidate_number, raw_booking_id, booking_ref, payload.qr_payload or ''] if isinstance(v, str) and v.strip()]
    if _cands:
        from sqlalchemy import or_, cast, String
        for _raw in _cands:
            _low = _raw.lower().strip()
            _u = _low.replace('tkt-', '').strip()
            _pat = f'%{_u}%'
            _t_conds = [func.lower(Ticket.ticket_number) == _low, func.lower(Ticket.ticket_number) == _u, func.lower(Ticket.ticket_number).contains(_u), cast(Ticket.id, String).ilike(_pat), cast(Ticket.booking_id, String).ilike(_pat), cast(Ticket.booking_seat_id, String).ilike(_pat)]
            t_m = db.scalars(select(Ticket).where(or_(*_t_conds)).with_for_update().limit(1)).first()
            if t_m is not None:
                return t_m
            try:
                _uid = uuid.UUID(_u)
                t_u = db.scalars(select(Ticket).where((Ticket.id == _uid) | (Ticket.booking_id == _uid) | (Ticket.booking_seat_id == _uid)).with_for_update().limit(1)).first()
                if t_u is not None:
                    return t_u
            except Exception:
                pass
            try:
                from app.models import Booking
                b_m = db.scalars(select(Booking).where((func.lower(Booking.booking_reference) == _low) | (func.lower(Booking.booking_reference) == _u) | (func.lower(Booking.booking_reference).contains(_u)) | (cast(Booking.id, String).ilike(_pat)))).first()
                if b_m is not None:
                    t_b = db.scalars(select(Ticket).where(Ticket.booking_id == b_m.id).with_for_update().limit(1)).first()
                    if t_b is not None:
                        return t_b
            except Exception:
                pass
    logger.warning(
        'Ticket not resolved for validation: ticket_id=%r candidate_number=%r booking_id=%r booking_ref=%r seat_id=%r',
        raw_ticket_id,
        candidate_number,
        raw_booking_id,
        booking_ref,
        raw_seat_id,
    )
    return None


# ============================================================================
# GET /tickets/health
# ============================================================================

@router.get(
    "/health",
    summary="Check ticket API availability",
)
def ticket_api_health() -> dict[str, str]:
    """Return basic API status without exposing configuration."""

    return {
        "service": "SmartTrip Ethiopia Ticket API",
        "status": "available",
    }


# ============================================================================
# GET /tickets
# ============================================================================

@router.get(
    "",
    response_model=TicketListResponse,
    summary="List the current passenger's tickets",
)
def list_my_tickets(
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    ticket_status: str | None = Query(
        default=None,
        alias="status",
        pattern="^(valid|used|cancelled|expired)$",
    ),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> TicketListResponse:
    """List tickets belonging only to the authenticated passenger."""

    try:
        owner_id = _current_user_id(current_user)

        filters = [Booking.user_id == owner_id]

        if ticket_status is not None:
            filters.append(Ticket.status == ticket_status)

        base_query = (
            select(Ticket)
            .join(Booking, Ticket.booking_id == Booking.id)
            .where(*filters)
        )

        count_query = (
            select(func.count(Ticket.id))
            .join(Booking, Ticket.booking_id == Booking.id)
            .where(*filters)
        )

        total = db.scalar(count_query) or 0

        tickets = db.scalars(
            base_query
            .order_by(
                Ticket.created_at.desc(),
                Ticket.id.desc(),
            )
            .offset((page - 1) * page_size)
            .limit(page_size)
        ).all()

        return TicketListResponse(
            items=[_ticket_response(ticket) for ticket in tickets],
            page=page,
            page_size=page_size,
            total=total,
            pages=ceil(total / page_size) if total else 0,
        )

    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Failed to list passenger tickets")

        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve tickets. Please try again.",
        ) from exc


# ============================================================================
# GET /tickets/number/{ticket_number}
# ============================================================================

@router.get(
    "/number/{ticket_number}",
    response_model=TicketResponse,
    summary="Get a ticket by number",
)
def get_my_ticket_by_number(
    ticket_number: str = Path(
        ...,
        min_length=1,
        max_length=100,
        description="Unique ticket number",
    ),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> TicketResponse:
    """Retrieve a ticket by number, restricted to its owner."""

    try:
        statement = (
            select(Ticket)
            .join(Booking, Ticket.booking_id == Booking.id)
            .where(
                func.lower(Ticket.ticket_number) == ticket_number.strip().lower(),
                Booking.user_id == _current_user_id(current_user),
            )
            .limit(1)
        )

        ticket = db.scalars(statement).first()

        if ticket is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Ticket not found.",
            )

        return _ticket_response(ticket)

    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Failed to retrieve ticket by number")

        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve this ticket.",
        ) from exc


# ============================================================================
# POST /tickets/validate
# ============================================================================

@router.post(
    "/validate",
    response_model=TicketValidationResponse,
    summary="Validate a ticket or QR code for boarding",
)
def validate_ticket(
    payload: TicketValidationRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> TicketValidationResponse:
    """
    Validate a ticket or QR payload for boarding.

    Authorized staff roles or the owning passenger can validate a ticket.
    A ticket must be valid, unexpired, and linked to a confirmed booking.
    """

    try:
        ticket = _resolve_ticket_for_validation(db, payload)

        if ticket is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Ticket not found.",
            )

        booking = _get_booking_or_404(db, ticket.booking_id)

        if (
            _current_user_role(current_user) not in STAFF_ROLES
            and booking.user_id != _current_user_id(current_user)
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You are not authorized to validate this ticket.",
            )

        if _value_as_string(booking.status) != "confirmed":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="The booking is not confirmed for boarding.",
            )

        _check_ticket_is_boardable(ticket)

        now = _now_for_timestamp(getattr(ticket, "used_at", None))

        ticket.status = _set_enum_compatible_value(
            ticket.status,
            "used",
        )
        ticket.used_at = now
        if hasattr(ticket, "validated_by"):
            ticket.validated_by = _current_user_id(current_user)

        db.add(ticket)
        db.commit()
        db.refresh(ticket)

        logger.info(
            "Ticket validated successfully: ticket_id=%s actor_id=%s",
            ticket.id,
            _current_user_id(current_user),
        )

        return TicketValidationResponse(
            valid=True,
            message="Ticket validated successfully. Active journey started.",
            ticket_id=ticket.id,
            ticket_number=ticket.ticket_number,
            ticket_status=_value_as_string(ticket.status),
            journey_status="active_journey",
            validated_at=ticket.used_at,
        )

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database failure during ticket validation")

        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to validate the ticket. Please try again.",
        ) from exc


# ============================================================================
# GET /tickets/{ticket_id}
# ============================================================================

@router.get(
    "/{ticket_id}",
    response_model=TicketResponse,
    summary="Get a ticket by ID",
)
def get_my_ticket(
    ticket_id: UUID = Path(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> TicketResponse:
    """Return a ticket only to its owning passenger."""

    try:
        ticket = _get_ticket_or_404(db, ticket_id)
        _require_ticket_owner(db, ticket, current_user)

        return _ticket_response(ticket)

    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Failed to retrieve ticket by ID")

        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve this ticket.",
        ) from exc
