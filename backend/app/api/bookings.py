
"""
SmartTrip Ethiopia
Booking Management API
----------------------

Responsibilities:
    - Create passenger bookings.
    - Reserve seats transactionally.
    - List and retrieve passenger-owned bookings.
    - Cancel eligible unpaid bookings.
    - Validate trip schedules, fares, and seat availability.
    - Prevent unauthorized access to another passenger's bookings.
    - Provide pagination, structured logging, and safe error handling.

Database:
    PostgreSQL 18 / PostGIS
ORM:
    SQLAlchemy 2.x
Framework:
    FastAPI

Important:
    This module uses the confirmed Booking, BookingSeat, Trip, and
    TripSeat column names. Payment confirmation and refunds must be
    handled by the payment service, not this router.
"""

from __future__ import annotations

import logging
import secrets
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from typing import Any
import uuid
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import get_current_user
from app.models import Booking, BookingSeat, Trip, TripSeat


logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/bookings",
    tags=["Bookings"],
)

# ---------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------

BOOKING_HOLD_MINUTES = 10
MAX_SEATS_PER_BOOKING = 10
DEFAULT_PAGE_SIZE = 20
MAX_PAGE_SIZE = 100

PENDING_PAYMENT = "pending_payment"
CONFIRMED = "confirmed"
CANCELLED = "cancelled"
SCHEDULED = "scheduled"
BOARDING = "boarding"
AVAILABLE = "available"
RESERVED = "reserved"


# ---------------------------------------------------------------------
# API request models
#
# These local models keep this router usable without assuming the
# internal field definitions of your existing app.schemas classes.
# ---------------------------------------------------------------------

class BookingCreateInput(BaseModel):
    """Validated information required to create a booking."""

    model_config = ConfigDict(extra="forbid")

    trip_id: UUID
    seat_ids: list[UUID] = Field(
        min_length=1,
        max_length=MAX_SEATS_PER_BOOKING,
    )
    passenger_name: str = Field(min_length=2, max_length=150)
    passenger_phone: str = Field(min_length=7, max_length=30)
    passenger_email: str | None = Field(default=None, max_length=254)
    service_fee: Decimal = Field(default=Decimal("0.00"), ge=0)
    discount_amount: Decimal = Field(default=Decimal("0.00"), ge=0)

    @field_validator("seat_ids")
    @classmethod
    def validate_unique_seats(cls, value: list[UUID]) -> list[UUID]:
        if len(value) != len(set(value)):
            raise ValueError("Duplicate seat IDs are not allowed.")
        return value

    @field_validator("passenger_name", "passenger_phone")
    @classmethod
    def validate_nonempty_text(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("This field cannot be empty.")
        return value

    @field_validator("passenger_email")
    @classmethod
    def normalize_email(cls, value: str | None) -> str | None:
        if value is None:
            return None
        value = value.strip().lower()
        return value or None


class BookingCancellationInput(BaseModel):
    """Reason for requesting cancellation of a booking."""

    model_config = ConfigDict(extra="forbid")

    reason: str = Field(
        default="Cancelled by passenger",
        min_length=3,
        max_length=250,
    )

    @field_validator("reason")
    @classmethod
    def validate_reason(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("Cancellation reason cannot be empty.")
        return value


# ---------------------------------------------------------------------
# Shared helpers
# ---------------------------------------------------------------------

def _enum_text(value: Any) -> str:
    """Normalize a SQLAlchemy/Python enum or string to lowercase text."""
    return str(getattr(value, "value", value)).lower()


def _enum_member_for_column(column: Any, value: str) -> Any:
    """
    Return the matching Python enum member when a mapped column uses an
    enum class. Fall back to a string for string-compatible columns.
    """
    column_type = column.property.columns[0].type
    enum_class = getattr(column_type, "enum_class", None)

    if enum_class is not None:
        for member in enum_class:
            if (
                _enum_text(member) == value.lower()
                or member.name.lower() == value.lower()
            ):
                return member

        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Configured database enum does not support '{value}'.",
        )

    return value


def _set_enum_field(instance: Any, field_name: str, value: str) -> None:
    """Set an enum-backed ORM attribute using its mapped column type."""
    column = getattr(type(instance), field_name)
    setattr(
        instance,
        field_name,
        _enum_member_for_column(column, value),
    )


def _authenticated_user_id(current_user: Any) -> Any:
    """Extract the authenticated user's primary key."""
    user_id = getattr(current_user, "id", None)

    if user_id is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication is required.",
        )

    return user_id


def _new_booking_reference() -> str:
    """Create a high-entropy public booking reference."""
    return f"ST-{secrets.token_hex(6).upper()}"


def _as_utc(value: datetime) -> datetime:
    """Normalize a datetime to UTC for comparisons."""
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def _booking_to_dict(booking: Booking) -> dict[str, Any]:
    """Serialize the confirmed Booking columns."""
    return {
        "id": str(booking.id),
        "booking_reference": booking.booking_reference,
        "user_id": str(booking.user_id),
        "trip_id": str(booking.trip_id),
        "passenger_name": booking.passenger_name,
        "passenger_phone": booking.passenger_phone,
        "passenger_email": booking.passenger_email,
        "seat_count": booking.seat_count,
        "subtotal": str(booking.subtotal),
        "service_fee": str(booking.service_fee),
        "discount_amount": str(booking.discount_amount),
        "total_amount": str(booking.total_amount),
        "currency": booking.currency,
        "status": _enum_text(booking.status),
        "expires_at": (
            booking.expires_at.isoformat()
            if booking.expires_at is not None
            else None
        ),
        "confirmed_at": (
            booking.confirmed_at.isoformat()
            if booking.confirmed_at is not None
            else None
        ),
        "cancelled_at": (
            booking.cancelled_at.isoformat()
            if booking.cancelled_at is not None
            else None
        ),
        "cancellation_reason": booking.cancellation_reason,
        "created_at": (
            booking.created_at.isoformat()
            if booking.created_at is not None
            else None
        ),
        "updated_at": (
            booking.updated_at.isoformat()
            if booking.updated_at is not None
            else None
        ),
    }


def _get_owned_booking(
    db: Session,
    booking_id: UUID,
    user_id: Any,
    *,
    for_update: bool = False,
) -> Booking:
    """
    Retrieve a booking belonging to the current user.

    Returning 404 for both nonexistent and other users' bookings avoids
    revealing whether another passenger's booking ID exists.
    """
    statement = select(Booking).where(
        Booking.id == booking_id,
        Booking.user_id == user_id,
    )

    if for_update:
        statement = statement.with_for_update()

    booking = db.scalar(statement)

    if booking is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Booking not found.",
        )

    return booking


def _validate_trip_for_booking(trip: Trip) -> None:
    """Reject trips that should not accept new reservations."""
    trip_status = _enum_text(trip.status)

    if trip_status not in {SCHEDULED, BOARDING}:
        logger.warning(
            "Booking rejected: reason=invalid_trip_status trip_id=%s status=%s",
            trip.id,
            trip_status,
        )
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This trip is not accepting bookings.",
        )

    if trip.departure_at is not None:
        departure_utc = _as_utc(trip.departure_at)
        now_utc = datetime.now(timezone.utc)
        if departure_utc <= now_utc:
            logger.warning(
                "Booking rejected: reason=departure_passed trip_id=%s departure_at=%s now_utc=%s",
                trip.id,
                departure_utc.isoformat(),
                now_utc.isoformat(),
            )
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="The trip departure time has passed.",
            )


def _validate_seat_relationships() -> None:
    """
    Fail explicitly if the confirmed seat relationships are changed.

    Confirmed columns:
        TripSeat: id, trip_id, seat_label, seat_status, seat_class,
                  extra_fare, created_at, updated_at
        BookingSeat: id, booking_id, trip_seat_id, seat_price, created_at
    """
    trip_seat_columns = {
        column.name for column in TripSeat.__table__.columns
    }
    booking_seat_columns = {
        column.name for column in BookingSeat.__table__.columns
    }

    required_trip_seat_columns = {
        "id",
        "trip_id",
        "seat_label",
        "seat_status",
        "extra_fare",
    }
    required_booking_seat_columns = {
        "booking_id",
        "trip_seat_id",
        "seat_price",
    }

    missing_trip_seat = required_trip_seat_columns - trip_seat_columns
    missing_booking_seat = required_booking_seat_columns - booking_seat_columns

    if missing_trip_seat or missing_booking_seat:
        logger.error(
            "Booking model mismatch: TripSeat missing=%s; "
            "BookingSeat missing=%s",
            sorted(missing_trip_seat),
            sorted(missing_booking_seat),
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="The booking database model configuration is incomplete.",
        )


# ---------------------------------------------------------------------
# Create booking
# ---------------------------------------------------------------------

@router.post(
    "",
    status_code=status.HTTP_201_CREATED,
    summary="Create a passenger booking",
)
def create_booking(
    payload: BookingCreateInput,
    current_user: Any = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """
    Reserve selected seats and create a pending-payment booking.

    The trip row is locked first, serializing booking attempts for that
    trip. Selected seat rows are then locked and validated before any
    reservation is written.

    A payment is not considered successful merely because this endpoint
    created a booking.
    """
    _validate_seat_relationships()
    user_id = _authenticated_user_id(current_user)

    try:
        # Lock the trip first to coordinate concurrent booking requests
        # for the same trip, including requests selecting different seats.
        trip = db.scalar(
            select(Trip)
            .where(Trip.id == payload.trip_id)
            .with_for_update()
        )

        if trip is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Trip not found.",
            )

        _validate_trip_for_booking(trip)

        # Lock selected seats in deterministic order.
        seats = list(
            db.scalars(
                select(TripSeat)
                .where(
                    TripSeat.id.in_(payload.seat_ids),
                    TripSeat.trip_id == payload.trip_id,
                )
                .order_by(TripSeat.id)
                .with_for_update()
            ).all()
        )

        if len(seats) != len(payload.seat_ids):
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="One or more seats do not belong to this trip.",
            )

        unavailable_labels = [
            seat.seat_label
            for seat in seats
            if _enum_text(seat.seat_status) != AVAILABLE
        ]

        if unavailable_labels:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail={
                    "message": "One or more seats are unavailable.",
                    "seat_labels": unavailable_labels,
                },
            )

        base_fare = Decimal(str(trip.fare))

        if base_fare < 0:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="The trip fare configuration is invalid.",
            )

        # Calculate the price per seat, including any seat-class surcharge.
        seat_prices: dict[UUID, Decimal] = {}

        for seat in seats:
            extra_fare = Decimal(str(seat.extra_fare or 0))

            if extra_fare < 0:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="A selected seat has an invalid fare surcharge.",
                )

            seat_prices[seat.id] = base_fare + extra_fare

        subtotal = sum(seat_prices.values(), Decimal("0.00"))
        service_fee = payload.service_fee
        discount_amount = payload.discount_amount

        if discount_amount > subtotal:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="The discount cannot exceed the subtotal.",
            )

        total_amount = subtotal + service_fee - discount_amount

        if total_amount < 0:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="The total booking amount cannot be negative.",
            )

        # Create the booking within the same transaction as seat allocation.
        booking = Booking(
            id=uuid.uuid4(),
            booking_reference=_new_booking_reference(),
            user_id=user_id,
            trip_id=trip.id,
            passenger_name=payload.passenger_name,
            passenger_phone=payload.passenger_phone,
            passenger_email=payload.passenger_email,
            seat_count=len(seats),
            subtotal=subtotal,
            service_fee=service_fee,
            discount_amount=discount_amount,
            total_amount=total_amount,
            currency=trip.currency,
            expires_at=(
                datetime.now(timezone.utc)
                + timedelta(minutes=BOOKING_HOLD_MINUTES)
            ),
        )
        _set_enum_field(booking, 'status', PENDING_PAYMENT)
        now_ts = datetime.now(timezone.utc)
        if hasattr(booking, 'created_at') and booking.created_at is None:
            booking.created_at = now_ts
        if hasattr(booking, 'updated_at') and booking.updated_at is None:
            booking.updated_at = now_ts

        db.add(booking)
        db.flush()

        for seat in seats:
            booking_seat = BookingSeat(
                id=uuid.uuid4(),
                booking_id=booking.id,
                trip_seat_id=seat.id,
                seat_price=seat_prices[seat.id],
            )
            if hasattr(booking_seat, 'created_at') and booking_seat.created_at is None:
                booking_seat.created_at = now_ts
            if hasattr(booking_seat, 'updated_at' ) and booking_seat.updated_at is None:
                booking_seat.updated_at = now_ts
            db.add(booking_seat)
            _set_enum_field(seat, "seat_status", RESERVED)

        # The trip lock and seat locks protect this transaction from
        # simultaneous requests that follow the same locking protocol.
        db.flush()

        db.commit()
        db.refresh(booking)

        logger.info(
            "Booking created: reference=%s user_id=%s trip_id=%s seats=%s",
            booking.booking_reference,
            user_id,
            trip.id,
            len(seats),
        )

        return _booking_to_dict(booking)

    except HTTPException:
        db.rollback()
        raise

    except IntegrityError as exc:
        db.rollback()
        logger.warning("Booking integrity conflict for user_id=%s trip_id=%s err=%s", user_id, payload.trip_id, repr(exc))
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                "The booking conflicts with an existing reservation. "
                "Refresh seat availability and try again."
            ),
        ) from exc

    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error while creating a booking.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to create the booking at this time.",
        ) from exc


# ---------------------------------------------------------------------
# List current passenger's bookings
# ---------------------------------------------------------------------

@router.get(
    "",
    summary="List the authenticated passenger's bookings",
)
def list_my_bookings(
    page: int = Query(default=1, ge=1),
    page_size: int = Query(
        default=DEFAULT_PAGE_SIZE,
        ge=1,
        le=MAX_PAGE_SIZE,
    ),
    booking_status: str | None = Query(
        default=None,
        alias="status",
        max_length=30,
    ),
    current_user: Any = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Return paginated bookings owned by the authenticated passenger."""
    user_id = _authenticated_user_id(current_user)

    statement = select(Booking).where(Booking.user_id == user_id)

    if booking_status is not None:
        allowed_statuses = {
            "pending_payment",
            "confirmed",
            "cancelled",
            "expired",
            "completed",
        }

        normalized_status = booking_status.strip().lower()

        if normalized_status not in allowed_statuses:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="Invalid booking status filter.",
            )

        statement = statement.where(
            Booking.status == normalized_status
        )

    total_statement = (
        select(func.count())
        .select_from(Booking)
        .where(Booking.user_id == user_id)
    )

    if booking_status is not None:
        total_statement = total_statement.where(
            Booking.status == booking_status.strip().lower()
        )

    try:
        total = db.scalar(total_statement) or 0

        bookings = list(
            db.scalars(
                statement
                .order_by(Booking.created_at.desc(), Booking.id.desc())
                .offset((page - 1) * page_size)
                .limit(page_size)
            ).all()
        )

        return {
            "items": [_booking_to_dict(item) for item in bookings],
            "pagination": {
                "page": page,
                "page_size": page_size,
                "total_items": total,
                "total_pages": (total + page_size - 1) // page_size,
            },
        }

    except SQLAlchemyError as exc:
        logger.exception("Database error while listing bookings.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve bookings at this time.",
        ) from exc


# ---------------------------------------------------------------------
# Get one booking
# ---------------------------------------------------------------------

@router.get(
    "/{booking_id}",
    summary="Retrieve a passenger-owned booking",
)
def get_booking(
    booking_id: UUID,
    current_user: Any = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """Retrieve a booking without exposing other passengers' records."""
    user_id = _authenticated_user_id(current_user)

    try:
        booking = _get_owned_booking(db, booking_id, user_id)
        result = _booking_to_dict(booking)

        # Include the seats allocated to this booking.
        booking_seats = list(
            db.scalars(
                select(BookingSeat)
                .where(BookingSeat.booking_id == booking.id)
                .order_by(BookingSeat.created_at, BookingSeat.id)
            ).all()
        )

        seat_ids = [item.trip_seat_id for item in booking_seats]

        seats_by_id: dict[Any, TripSeat] = {}

        if seat_ids:
            seats_by_id = {
                seat.id: seat
                for seat in db.scalars(
                    select(TripSeat).where(TripSeat.id.in_(seat_ids))
                ).all()
            }

        result["seats"] = [
            {
                "trip_seat_id": str(item.trip_seat_id),
                "seat_label": (
                    seats_by_id[item.trip_seat_id].seat_label
                    if item.trip_seat_id in seats_by_id
                    else None
                ),
                "seat_price": str(item.seat_price),
                "seat_status": (
                    _enum_text(
                        seats_by_id[item.trip_seat_id].seat_status
                    )
                    if item.trip_seat_id in seats_by_id
                    else None
                ),
            }
            for item in booking_seats
        ]

        return result

    except HTTPException:
        raise

    except SQLAlchemyError as exc:
        logger.exception("Database error while retrieving a booking.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to retrieve the booking at this time.",
        ) from exc


# ---------------------------------------------------------------------
# Cancel booking
# ---------------------------------------------------------------------

@router.post(
    "/{booking_id}/cancel",
    summary="Cancel an eligible booking",
)
def cancel_booking(
    booking_id: UUID,
    payload: BookingCancellationInput,
    current_user: Any = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    """
    Cancel an unpaid booking and release its reserved seats.

    Confirmed bookings are intentionally not cancelled here because a
    paid booking may require a refund, provider reconciliation, and
    cancellation-policy checks. Those operations belong in the booking
    and payment services.
    """
    user_id = _authenticated_user_id(current_user)

    try:
        # Lock the booking before changing its state.
        booking = _get_owned_booking(
            db,
            booking_id,
            user_id,
            for_update=True,
        )

        if _enum_text(booking.status) != PENDING_PAYMENT:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=(
                    "Only bookings awaiting payment can be cancelled "
                    "through this endpoint. Confirmed bookings require "
                    "the payment-aware cancellation workflow."
                ),
            )

        # Lock the trip before locking its seats, following the same
        # trip-then-seat ordering used by create_booking.
        trip = db.scalar(
            select(Trip)
            .where(Trip.id == booking.trip_id)
            .with_for_update()
        )

        booking_seats = list(
            db.scalars(
                select(BookingSeat)
                .where(BookingSeat.booking_id == booking.id)
                .order_by(BookingSeat.trip_seat_id)
            ).all()
        )

        trip_seat_ids = [
            item.trip_seat_id for item in booking_seats
        ]

        trip_seats: list[TripSeat] = []

        if trip_seat_ids:
            trip_seats = list(
                db.scalars(
                    select(TripSeat)
                    .where(TripSeat.id.in_(trip_seat_ids))
                    .order_by(TripSeat.id)
                    .with_for_update()
                ).all()
            )

        now = datetime.now(timezone.utc)

        # Mark the booking as cancelled.
        _set_enum_field(booking, "status", CANCELLED)
        booking.cancelled_at = now
        booking.cancellation_reason = payload.reason

        # Release only seats still reserved by this pending booking.
        released_count = 0

        for seat in trip_seats:
            if _enum_text(seat.seat_status) == RESERVED:
                _set_enum_field(seat, "seat_status", AVAILABLE)
                released_count += 1

        # Keep the cached available-seat count synchronized if present.
        # The seat status remains the source of truth for allocation.
        if trip is not None and released_count:
            if trip.available_seats is not None:
                trip.available_seats += released_count

        db.flush()
        db.commit()
        db.refresh(booking)

        logger.info(
            "Booking cancelled: reference=%s user_id=%s seats_released=%s",
            booking.booking_reference,
            user_id,
            released_count,
        )

        result = _booking_to_dict(booking)
        result["seats_released"] = released_count
        return result

    except HTTPException:
        db.rollback()
        raise

    except IntegrityError as exc:
        db.rollback()
        logger.warning(
            "Booking cancellation integrity conflict: booking_id=%s",
            booking_id,
        )
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="The booking could not be cancelled because of a data conflict.",
        ) from exc

    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception(
            "Database error while cancelling booking_id=%s",
            booking_id,
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to cancel the booking at this time.",
        ) from exc
