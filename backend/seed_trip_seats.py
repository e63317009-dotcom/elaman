"""Production-grade seat inventory seeder for SmartTrip Ethiopia."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from datetime import datetime, timezone
from decimal import Decimal
import logging
import sys
import uuid

from sqlalchemy import inspect, select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import SessionLocal
from app.models import Trip, TripSeat

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)-7s | %(name)s | %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
logger = logging.getLogger("smarttrip.seed_trip_seats")

COACH_COLUMNS: tuple[str, ...] = ("A", "B", "C", "D")
DEFAULT_SEAT_COUNT: int = 45
MIN_INFERRED_SEAT_COUNT: int = 20
VIP_EXTRA_FARE: Decimal = Decimal("50.00")
STANDARD_EXTRA_FARE: Decimal = Decimal("0.00")
STATUS_AVAILABLE: str = "available"


@dataclass(frozen=True)
class SeatSpec:
    seat_label: str
    seat_class: str
    extra_fare: Decimal


def build_coach_seat_plan(total_seats: int) -> list[SeatSpec]:
    """Generate a deterministic 2+2 coach seat plan with row-1 VIP seats."""
    count = total_seats if total_seats > 0 else DEFAULT_SEAT_COUNT
    plan: list[SeatSpec] = []
    row = 1

    while len(plan) < count:
        for col in COACH_COLUMNS:
            if len(plan) >= count:
                break
            is_vip = row == 1
            plan.append(
                SeatSpec(
                    seat_label=f"{row}{col}",
                    seat_class="vip" if is_vip else "standard",
                    extra_fare=VIP_EXTRA_FARE if is_vip else STANDARD_EXTRA_FARE,
                )
            )
        row += 1

    return plan


def _resolve_target_seat_count(trip: Trip, fallback_seats: int) -> int:
    """Determine target seat count safely without triggering lazy-load errors."""
    state = inspect(trip)
    if "vehicle" not in state.unloaded:
        vehicle = getattr(trip, "vehicle", None)
        capacity = getattr(vehicle, "capacity", None)
        if isinstance(capacity, int) and capacity > 0:
            return capacity

    current_available = getattr(trip, "available_seats", None)
    if isinstance(current_available, int) and current_available >= MIN_INFERRED_SEAT_COUNT:
        return current_available

    return fallback_seats if fallback_seats > 0 else DEFAULT_SEAT_COUNT


def _normalize_status(raw_status: object) -> str:
    if raw_status is None:
        return ""
    return str(raw_status).strip().lower()


def _is_past_or_closed_trip(trip: Trip, now_naive: datetime) -> bool:
    status = _normalize_status(getattr(trip, "status", ""))
    if status in {"cancelled", "canceled", "completed", "arrived", "departed"}:
        return True

    departure_at = getattr(trip, "departure_at", None)
    if isinstance(departure_at, datetime):
        dep_naive = (
            departure_at.astimezone(timezone.utc).replace(tzinfo=None)
            if departure_at.tzinfo is not None
            else departure_at
        )
        if dep_naive < now_naive:
            return True

    return False


def seed_trip_seats(
    default_seats: int = DEFAULT_SEAT_COUNT,
    reset_available: bool = False,
    skip_past_trips: bool = False,
    dry_run: bool = False,
) -> None:
    """Seed and synchronize TripSeat rows and Trip.available_seats across trips."""
    now_naive = datetime.now(timezone.utc).replace(tzinfo=None)

    created_seats = 0
    reactivated_seats = 0
    synced_trips = 0
    skipped_trips = 0
    processed_trips = 0

    db: Session = SessionLocal()
    try:
        trips = db.execute(select(Trip)).scalars().all()
        logger.info("Found %d trips in database.", len(trips))

        for trip in trips:
            if skip_past_trips and _is_past_or_closed_trip(trip, now_naive):
                skipped_trips += 1
                continue

            processed_trips += 1
            existing_seats = (
                db.execute(
                    select(TripSeat).where(TripSeat.trip_id == trip.id)
                )
                .scalars()
                .all()
            )

            existing_by_label: dict[str, TripSeat] = {}
            for seat in existing_seats:
                label_key = (seat.seat_label or "").strip().upper()
                if label_key and label_key not in existing_by_label:
                    existing_by_label[label_key] = seat

            target_count = _resolve_target_seat_count(trip, default_seats)
            seat_plan = build_coach_seat_plan(target_count)

            for spec in seat_plan:
                existing_seat = existing_by_label.get(spec.seat_label)
                if existing_seat is None:
                    new_seat = TripSeat(
                        id=uuid.uuid4(),
                        trip_id=trip.id,
                        seat_label=spec.seat_label,
                        seat_status=STATUS_AVAILABLE,
                        seat_class=spec.seat_class,
                        extra_fare=spec.extra_fare,
                        created_at=now_naive,
                        updated_at=now_naive,
                    )
                    db.add(new_seat)
                    existing_seats.append(new_seat)
                    created_seats += 1
                elif reset_available and _normalize_status(existing_seat.seat_status) != STATUS_AVAILABLE:
                    existing_seat.seat_status = STATUS_AVAILABLE
                    if hasattr(existing_seat, "updated_at"):
                        existing_seat.updated_at = now_naive
                    reactivated_seats += 1

            available_count = sum(
                1
                for seat in existing_seats
                if _normalize_status(seat.seat_status) == STATUS_AVAILABLE
            )

            if trip.available_seats != available_count:
                trip.available_seats = available_count
                if hasattr(trip, "updated_at"):
                    trip.updated_at = now_naive
                synced_trips += 1

        if dry_run:
            db.rollback()
            logger.info(
                "Dry-run complete (no DB changes committed) | processed_trips=%d | skipped_trips=%d | would_create_seats=%d | would_reactivate_seats=%d | would_sync_trips=%d",
                processed_trips,
                skipped_trips,
                created_seats,
                reactivated_seats,
                synced_trips,
            )
            return

        db.commit()
        logger.info(
            "Seat seeding committed successfully | processed_trips=%d | skipped_trips=%d | created_seats=%d | reactivated_seats=%d | synced_trips=%d",
            processed_trips,
            skipped_trips,
            created_seats,
            reactivated_seats,
            synced_trips,
        )

    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error during seat seeding; rolled back transaction: %s", exc)
        raise
    except Exception as exc:
        db.rollback()
        logger.exception("Unexpected error during seat seeding; rolled back transaction: %s", exc)
        raise
    finally:
        db.close()


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Seed intercity coach seat inventory for SmartTrip Ethiopia trips."
    )
    parser.add_argument(
        "--default-seats",
        type=int,
        default=DEFAULT_SEAT_COUNT,
        help=f"Default number of seats per trip when capacity is not specified (default: {DEFAULT_SEAT_COUNT}).",
    )
    parser.add_argument(
        "--reset-available",
        action="store_true",
        help="Set existing non-available seats back to 'available'.",
    )
    parser.add_argument(
        "--skip-past-trips",
        action="store_true",
        help="Skip trips that have already departed/closed or have past departure timestamps.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Preview seat seeding changes and roll back without committing to the database.",
    )
    return parser.parse_args(argv)


if __name__ == "__main__":
    args = parse_args()
    if args.default_seats <= 0:
        logger.error("--default-seats must be a positive integer (got %d).", args.default_seats)
        sys.exit(2)

    seed_trip_seats(
        default_seats=args.default_seats,
        reset_available=args.reset_available,
        skip_past_trips=args.skip_past_trips,
        dry_run=args.dry_run,
    )