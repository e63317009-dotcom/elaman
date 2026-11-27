"""
SmartTrip Ethiopia — Booking Service

Responsibilities:
- Create and validate passenger bookings.
- Lock selected seats to prevent concurrent double-booking.
- Calculate fares and booking totals.
- Reserve seats with an expiry time.
- Retrieve booking details and passenger booking history.
- Confirm bookings after successful payment.
- Cancel bookings and release reserved seats.
- Expire unpaid bookings.

Important:
- Uses the existing SQLAlchemy models and database schema.
- Does not create, drop, or alter database tables.
- Does not process payments directly.
- Payment confirmation must be initiated by a trusted backend payment workflow.
"""

from __future__ import annotations

import logging
import secrets
import string
from datetime import datetime, timedelta, timezone
from decimal import Decimal, ROUND_HALF_UP
from typing import Any
from uuid import UUID

from fastapi import HTTPException, status
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.config import settings
from app.models import Booking, BookingSeat, Trip, TripSeat

logger = logging.getLogger("smarttrip.booking_service")


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

DEFAULT_BOOKING_HOLD_MINUTES = 10
MAX_BOOKING_SEATS = 20
MONEY_PLACES = Decimal("0.01")
ZERO_MONEY = Decimal("0.00")
BOOKABLE_TRIP_STATUSES = {"scheduled", "active", "open", "boarding"}


# ---------------------------------------------------------------------------
# Common helpers
# ---------------------------------------------------------------------------

def _now() -> datetime:
    """Return a timezone-aware UTC timestamp."""
    return datetime.now(timezone.utc)


def _money(value: Any) -> Decimal:
    """Convert a numeric amount into a two-decimal monetary value."""
    return Decimal(str(value)).quantize(
        MONEY_PLACES,
        rounding=ROUND_HALF_UP,
    )


def _enum_value(value: Any) -> str:
    """Normalize a string or Python enum to its database value."""
    return str(getattr(value, "value", value)).strip().lower()


def _field(model: type, *names: str) -> Any:
    """Find the first existing mapped field on a model."""
    for name in names:
        if hasattr(model, name):
            return getattr(model, name)

    raise RuntimeError(
        f"{model.__name__} is missing an expected field: "
        f"{', '.join(names)}"
    )


def _instance_field(instance: Any, *names: str) -> Any:
    """Read the first existing attribute from a model instance."""
    for name in names:
        if hasattr(instance, name):
            return getattr(instance, name)

    raise RuntimeError(
        f"{type(instance).__name__} is missing an expected attribute: "
        f"{', '.join(names)}"
    )


def _set_instance_field(
    instance: Any,
    value: Any,
    *names: str,
) -> None:
    """Set the first existing attribute on a model instance."""
    for name in names:
        if hasattr(instance, name):
            setattr(instance, name, value)
            return

    raise RuntimeError(
        f"{type(instance).__name__} is missing an expected field: "
        f"{', '.join(names)}"
    )


def _enum_member_for_field(
    model: type,
    field_names: tuple[str, ...],
    value: str,
) -> Any:
    """
    Return the Python enum member expected by a mapped SQLAlchemy field.

    SQLAlchemy Enum columns may use a Python Enum class. This helper supports
    that case and also supports columns configured to accept plain strings.
    """
    for name in field_names:
        if not hasattr(model, name):
            continue

        column = getattr(model, name).property.columns[0]
        enum_class = getattr(column.type, "enum_class", None)

        if enum_class is None:
            continue

        for member in enum_class:
            if _enum_value(member) == value.lower():
                return member

            if member.name.lower() == value.lower():
                return member

        raise RuntimeError(
            f"Enum value {value!r} is not supported by "
            f"{model.__name__}.{name}."
        )

    return value


def _status_value(
    model: type,
    value: str,
    *field_names: str,
) -> Any:
    """Resolve a status value for the model's mapped enum column."""
    return _enum_member_for_field(model, field_names, value)


def _not_found(message: str = "Booking was not found.") -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_404_NOT_FOUND,
        detail=message,
    )


def _conflict(message: str) -> HTTPException:
    logger.warning("[SmartTrip Booking 409] %s", message)
    return HTTPException(
        status_code=status.HTTP_409_CONFLICT,
        detail=message,
    )


def _invalid(message: str) -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
        detail=message,
    )


def _database_unavailable() -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail="The booking service is temporarily unavailable.",
    )


def _commit_or_rollback(db: Session) -> None:
    """Commit the current transaction and translate database errors."""
    try:
        db.commit()
    except IntegrityError as exc:
        db.rollback()
        raise _conflict(
            f"The booking conflicts with an existing database record ({exc.orig})."
        ) from None
    except SQLAlchemyError:
        db.rollback()
        raise _database_unavailable() from None


def _generate_booking_reference() -> str:
    """
    Generate a human-readable reference.

    The database unique constraint remains the final protection against
    reference collisions.
    """
    alphabet = string.ascii_uppercase + string.digits
    suffix = "".join(secrets.choice(alphabet) for _ in range(8))
    return f"ST{suffix}"


def _booking_hold_minutes() -> int:
    """Use a configured hold duration if one exists; otherwise use 10 minutes."""
    for name in (
        "booking_hold_minutes",
        "booking_expiry_minutes",
        "reservation_hold_minutes",
    ):
        value = getattr(settings, name, None)

        if value is not None:
            try:
                minutes = int(value)
            except (TypeError, ValueError):
                continue

            if 1 <= minutes <= 120:
                return minutes

    return DEFAULT_BOOKING_HOLD_MINUTES


def _is_deleted(instance: Any) -> bool:
    return getattr(instance, "deleted_at", None) is not None


# ---------------------------------------------------------------------------
# Trip and seat validation
# ---------------------------------------------------------------------------

def _get_trip_for_update(
    db: Session,
    trip_id: UUID,
) -> Trip:
    """
    Lock the trip row while creating a booking.

    Selected seat rows are also locked individually. PostgreSQL row locks
    coordinate concurrent booking transactions across application workers.
    """
    trip_id_column = _field(Trip, "id")
    statement = (
        select(Trip)
        .where(trip_id_column == trip_id)
        .with_for_update()
    )

    trip = db.scalar(statement)

    if trip is None or _is_deleted(trip):
        raise _not_found("Trip was not found.")

    trip_status = _enum_value(
        _instance_field(trip, "trip_status", "status")
    )

    if trip_status not in BOOKABLE_TRIP_STATUSES:
        raise _conflict(
            f"Trip status '{trip_status}' is not accepting new bookings."
        )

    departure = _instance_field(
        trip,
        "departure_time",
        "scheduled_departure",
        "departure_at",
    )

    if departure is not None:
        now = _now()

        if departure.tzinfo is None:
            departure = departure.replace(tzinfo=timezone.utc)

        if departure <= now:
            raise _conflict(
                f"Trip departure time ({departure.isoformat()}) has already passed (now={now.isoformat()})."
            )

    return trip


def _get_locked_seats(
    db: Session,
    trip_id: UUID,
    seat_ids: list[UUID],
) -> list[TripSeat]:
    """Retrieve and lock the requested seats in deterministic order."""
    if not seat_ids:
        raise _invalid("Select at least one seat.")

    if len(seat_ids) > MAX_BOOKING_SEATS:
        raise _invalid(
            f"A booking cannot contain more than {MAX_BOOKING_SEATS} seats."
        )

    if len(seat_ids) != len(set(seat_ids)):
        raise _invalid("Duplicate seat IDs are not allowed.")

    seat_id_column = _field(TripSeat, "id")
    seat_trip_column = _field(TripSeat, "trip_id")

    statement = (
        select(TripSeat)
        .where(
            seat_trip_column == trip_id,
            seat_id_column.in_(seat_ids),
        )
        .order_by(seat_id_column)
        .with_for_update()
    )

    seats = list(db.scalars(statement).all())

    if len(seats) != len(seat_ids):
        raise _invalid(
            "One or more selected seats do not belong to this trip."
        )

    return seats


def _ensure_seats_available(seats: list[TripSeat]) -> None:
    for seat in seats:
        seat_status = _enum_value(
            _instance_field(seat, "seat_status", "status")
        )

        if seat_status != "available":
            label = getattr(seat, "seat_label", None) or getattr(seat, "seat_number", None) or seat.id
            raise _conflict(
                f"Seat {label} status is '{seat_status}' (not available)."
            )


def _set_seat_status(seat: TripSeat, value: str) -> None:
    status_value = _status_value(
        TripSeat,
        value,
        ("seat_status", "status"),
    )
    _set_instance_field(
        seat,
        status_value,
        "seat_status",
        "status",
    )


# ---------------------------------------------------------------------------
# Price calculation
# ---------------------------------------------------------------------------

def _seat_price(trip: Trip, seat: TripSeat) -> Decimal:
    """Calculate the price for one seat using the trip fare and seat extra fare."""
    base_fare = _money(_instance_field(trip, "fare"))
    extra_fare_value = getattr(seat, "extra_fare", None)
    extra_fare = _money(extra_fare_value or ZERO_MONEY)

    if base_fare < ZERO_MONEY or extra_fare < ZERO_MONEY:
        raise _conflict("The trip contains an invalid seat fare.")

    return _money(base_fare + extra_fare)


def _calculate_totals(
    seats: list[TripSeat],
    trip: Trip,
) -> dict[str, Decimal]:
    subtotal = _money(
        sum(
            (_seat_price(trip, seat) for seat in seats),
            start=ZERO_MONEY,
        )
    )

    service_fee = ZERO_MONEY
    discount_amount = ZERO_MONEY
    total_amount = _money(subtotal + service_fee - discount_amount)

    if total_amount <= ZERO_MONEY:
        raise _conflict("The booking total must be greater than zero.")

    return {
        "subtotal": subtotal,
        "service_fee": service_fee,
        "discount_amount": discount_amount,
        "total_amount": total_amount,
    }


# ---------------------------------------------------------------------------
# Create a booking
# ---------------------------------------------------------------------------

def create_booking(
    db: Session,
    user_id: UUID,
    payload: Any,
) -> Booking:
    """
    Reserve seats and create a pending-payment booking.

    The caller must pass the authenticated user's UUID, never a user ID
    supplied directly by an untrusted request body.
    """
    try:
        trip_id = UUID(str(payload.trip_id))
        seat_ids = [UUID(str(value)) for value in payload.seat_ids]
    except (ValueError, TypeError, AttributeError):
        raise _invalid("The trip ID or seat IDs are invalid.") from None

    try:
        trip = _get_trip_for_update(db, trip_id)
        seats = _get_locked_seats(db, trip_id, seat_ids)
        _ensure_seats_available(seats)

        totals = _calculate_totals(seats, trip)
        currency = str(
            _instance_field(trip, "currency")
        ).strip().upper()

        hold_until = _now() + timedelta(
            minutes=_booking_hold_minutes()
        )

        booking_status = _status_value(
            Booking,
            "pending_payment",
            ("booking_status", "status"),
        )

        booking = Booking(
            booking_reference=_generate_booking_reference(),
            user_id=user_id,
            trip_id=trip_id,
            passenger_name=payload.passenger_name.strip(),
            passenger_phone=payload.passenger_phone.strip(),
            passenger_email=(
                payload.passenger_email.strip().lower()
                if payload.passenger_email
                else None
            ),
            seat_count=len(seats),
            subtotal=totals["subtotal"],
            service_fee=totals["service_fee"],
            discount_amount=totals["discount_amount"],
            total_amount=totals["total_amount"],
            currency=currency,
            booking_status=booking_status,
            expires_at=hold_until,
        )

        db.add(booking)
        db.flush()

        for seat in seats:
            booking_seat = BookingSeat(
                booking_id=booking.id,
                trip_seat_id=seat.id,
                seat_price=_seat_price(trip, seat),
            )
            db.add(booking_seat)

            _set_seat_status(seat, "reserved")

        available_seats_column = getattr(
            Trip,
            "available_seats",
            None,
        )

        if available_seats_column is not None:
            current_available = int(
                getattr(trip, "available_seats", 0) or 0
            )

            if current_available < len(seats):
                raise _conflict(
                    f"available_seats ({current_available}) is less than requested seats ({len(seats)})."
                )

            trip.available_seats = current_available - len(seats)

        db.commit()
        db.refresh(booking)

        return booking

    except HTTPException:
        db.rollback()
        raise

    except IntegrityError as exc:
        db.rollback()
        raise _conflict(
            f"Database integrity conflict while creating booking: {exc.orig}"
        ) from None

    except SQLAlchemyError:
        db.rollback()
        raise _database_unavailable() from None


# ---------------------------------------------------------------------------
# Retrieve bookings
# ---------------------------------------------------------------------------

def get_booking(
    db: Session,
    booking_id: UUID,
    user_id: UUID,
) -> Booking:
    """Retrieve a booking owned by the authenticated user."""
    statement = select(Booking).where(
        _field(Booking, "id") == booking_id,
        _field(Booking, "user_id") == user_id,
    )

    try:
        booking = db.scalar(statement)

        if booking is None:
            raise _not_found()

        return booking

    except HTTPException:
        raise
    except SQLAlchemyError:
        raise _database_unavailable() from None


def get_booking_by_reference(
    db: Session,
    booking_reference: str,
    user_id: UUID,
) -> Booking:
    """Retrieve a booking by its reference, restricted to its owner."""
    reference_column = _field(Booking, "booking_reference")

    statement = select(Booking).where(
        reference_column == booking_reference.strip().upper(),
        _field(Booking, "user_id") == user_id,
    )

    try:
        booking = db.scalar(statement)

        if booking is None:
            raise _not_found()

        return booking

    except HTTPException:
        raise
    except SQLAlchemyError:
        raise _database_unavailable() from None


def list_user_bookings(
    db: Session,
    user_id: UUID,
    *,
    page: int = 1,
    page_size: int = 20,
    booking_status: str | None = None,
) -> dict[str, Any]:
    """Return paginated booking history for one passenger."""
    if page < 1:
        raise _invalid("Page must be greater than or equal to 1.")

    if not 1 <= page_size <= 100:
        raise _invalid("Page size must be between 1 and 100.")

    filters = [_field(Booking, "user_id") == user_id]

    if booking_status:
        filters.append(
            func.lower(
                _field(Booking, "booking_status", "status").cast(
                    __import__("sqlalchemy").String
                )
            )
            == booking_status.strip().lower()
        )

    try:
        count_statement = (
            select(func.count())
            .select_from(Booking)
            .where(*filters)
        )

        total = db.scalar(count_statement) or 0

        statement = (
            select(Booking)
            .where(*filters)
            .order_by(_field(Booking, "created_at").desc())
            .offset((page - 1) * page_size)
            .limit(page_size)
        )

        items = list(db.scalars(statement).all())

        return {
            "items": items,
            "total": total,
            "page": page,
            "page_size": page_size,
            "pages": (total + page_size - 1) // page_size,
        }

    except SQLAlchemyError:
        raise _database_unavailable() from None


# ---------------------------------------------------------------------------
# Booking status helpers
# ---------------------------------------------------------------------------

def _lock_booking(
    db: Session,
    booking_id: UUID,
) -> Booking:
    statement = (
        select(Booking)
        .where(_field(Booking, "id") == booking_id)
        .with_for_update()
    )

    booking = db.scalar(statement)

    if booking is None:
        raise _not_found()

    return booking


def _booking_seats(
    db: Session,
    booking_id: UUID,
) -> list[BookingSeat]:
    statement = select(BookingSeat).where(
        _field(BookingSeat, "booking_id") == booking_id
    )

    return list(db.scalars(statement).all())


def _lock_trip_seats_for_booking(
    db: Session,
    booking_id: UUID,
) -> list[TripSeat]:
    booking_seats = _booking_seats(db, booking_id)

    if not booking_seats:
        return []

    seat_ids = [
        _instance_field(record, "trip_seat_id")
        for record in booking_seats
    ]

    statement = (
        select(TripSeat)
        .where(_field(TripSeat, "id").in_(seat_ids))
        .order_by(_field(TripSeat, "id"))
        .with_for_update()
    )

    return list(db.scalars(statement).all())


def _restore_trip_availability(
    db: Session,
    trip_id: UUID,
    number_of_seats: int,
) -> None:
    """Return released seats to the trip's available-seat counter."""
    trip = db.scalar(
        select(Trip)
        .where(_field(Trip, "id") == trip_id)
        .with_for_update()
    )

    if trip is None:
        return

    available_seats = getattr(trip, "available_seats", None)

    if available_seats is not None:
        trip.available_seats = int(available_seats) + number_of_seats


# ---------------------------------------------------------------------------
# Confirm booking after trusted payment verification
# ---------------------------------------------------------------------------

def confirm_booking(
    db: Session,
    booking_id: UUID,
) -> Booking:
    """
    Confirm a booking after the payment service verifies successful payment.

    This function does not verify payment-provider callbacks itself. Only a
    trusted backend payment workflow should call it after verifying the
    provider response and recording the successful payment.
    """
    try:
        booking = _lock_booking(db, booking_id)

        current_status = _enum_value(
            _instance_field(booking, "booking_status", "status")
        )

        if current_status == "confirmed":
            return booking

        if current_status != "pending_payment":
            raise _conflict(
                "Only pending-payment bookings can be confirmed."
            )

        expires_at = getattr(booking, "expires_at", None)

        if expires_at is not None:
            if expires_at.tzinfo is None:
                expires_at = expires_at.replace(tzinfo=timezone.utc)

            if expires_at <= _now():
                raise _conflict(
                    "The booking hold has expired. Create a new booking."
                )

        seats = _lock_trip_seats_for_booking(db, booking_id)

        if len(seats) != int(
            _instance_field(booking, "seat_count")
        ):
            raise _conflict(
                "The booking seat records are incomplete."
            )

        for seat in seats:
            if _enum_value(
                _instance_field(seat, "seat_status", "status")
            ) != "reserved":
                raise _conflict(
                    "One or more seats are no longer reserved by this booking."
                )

        _set_instance_field(
            booking,
            _status_value(
                Booking,
                "confirmed",
                ("booking_status", "status"),
            ),
            "booking_status",
            "status",
        )

        _set_instance_field(
            booking,
            _now(),
            "confirmed_at",
        )

        for seat in seats:
            _set_seat_status(seat, "booked")

        db.commit()
        db.refresh(booking)

        return booking

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError:
        db.rollback()
        raise _database_unavailable() from None


# ---------------------------------------------------------------------------
# Cancel booking
# ---------------------------------------------------------------------------

def cancel_booking(
    db: Session,
    booking_id: UUID,
    user_id: UUID,
    *,
    reason: str | None = None,
    allow_operator: bool = False,
) -> Booking:
    """
    Cancel a booking.

    Passenger cancellation is restricted to the booking owner. A trusted
    operator/admin workflow may explicitly set allow_operator=True after
    performing its own authorization.

    Successful payments and refunds must be handled by the payment service.
    """
    try:
        booking = _lock_booking(db, booking_id)

        if not allow_operator and booking.user_id != user_id:
            raise _not_found()

        current_status = _enum_value(
            _instance_field(booking, "booking_status", "status")
        )

        if current_status == "cancelled":
            return booking

        if current_status in {"completed", "expired"}:
            raise _conflict(
                f"A {current_status} booking cannot be cancelled."
            )

        if current_status == "confirmed":
            raise _conflict(
                "This booking is confirmed. Use the authorized cancellation "
                "and refund workflow before releasing its seats."
            )

        if current_status != "pending_payment":
            raise _conflict("This booking cannot be cancelled.")

        trip_id = _instance_field(booking, "trip_id")
        seats = _lock_trip_seats_for_booking(db, booking_id)

        released_count = 0

        for seat in seats:
            seat_status = _enum_value(
                _instance_field(seat, "seat_status", "status")
            )

            if seat_status == "reserved":
                _set_seat_status(seat, "available")
                released_count += 1

        _restore_trip_availability(
            db,
            trip_id,
            released_count,
        )

        _set_instance_field(
            booking,
            _status_value(
                Booking,
                "cancelled",
                ("booking_status", "status"),
            ),
            "booking_status",
            "status",
        )

        _set_instance_field(
            booking,
            _now(),
            "cancelled_at",
        )

        if hasattr(booking, "cancellation_reason"):
            booking.cancellation_reason = (
                reason.strip()[:500] if reason else None
            )

        db.commit()
        db.refresh(booking)

        return booking

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError:
        db.rollback()
        raise _database_unavailable() from None


# ---------------------------------------------------------------------------
# Expire unpaid bookings
# ---------------------------------------------------------------------------

def expire_pending_bookings(
    db: Session,
    *,
    batch_size: int = 100,
) -> int:
    """
    Expire unpaid bookings whose reservation hold has elapsed.

    Designed to be called by a scheduled background job. It is not a
    substitute for payment-provider verification or payment reconciliation.
    """
    if not 1 <= batch_size <= 1000:
        raise _invalid("Batch size must be between 1 and 1000.")

    now = _now()

    try:
        statement = (
            select(Booking)
            .where(
                _field(Booking, "booking_status", "status")
                == _status_value(
                    Booking,
                    "pending_payment",
                    ("booking_status", "status"),
                ),
                _field(Booking, "expires_at") <= now,
            )
            .order_by(_field(Booking, "expires_at"))
            .limit(batch_size)
            .with_for_update(skip_locked=True)
        )

        expired_bookings = list(db.scalars(statement).all())
        expired_count = 0

        for booking in expired_bookings:
            booking_id = _instance_field(booking, "id")
            trip_id = _instance_field(booking, "trip_id")
            seats = _lock_trip_seats_for_booking(db, booking_id)
            released_count = 0

            for seat in seats:
                if _enum_value(
                    _instance_field(seat, "seat_status", "status")
                ) == "reserved":
                    _set_seat_status(seat, "available")
                    released_count += 1

            _restore_trip_availability(
                db,
                trip_id,
                released_count,
            )

            _set_instance_field(
                booking,
                _status_value(
                    Booking,
                    "expired",
                    ("booking_status", "status"),
                ),
                "booking_status",
                "status",
            )

            expired_count += 1

        db.commit()
        return expired_count

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError:
        db.rollback()
        raise _database_unavailable() from None