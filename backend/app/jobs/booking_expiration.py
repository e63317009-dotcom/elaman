"""Scheduled expiration worker for unpaid SmartTrip bookings."""

from __future__ import annotations

import logging
import signal
import threading

from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app.database import SessionLocal, engine
from app.services.booking_service import expire_pending_bookings

POLL_INTERVAL_SECONDS = 60
BATCH_SIZE = 100
ADVISORY_LOCK_ID = 73120261202

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)s | %(name)s | %(message)s",
)
logger = logging.getLogger("smarttrip.booking_expiration")
shutdown_event = threading.Event()


def request_shutdown(signum: int, frame: object) -> None:
    logger.info("Shutdown signal received: %s", signum)
    shutdown_event.set()


def main() -> int:
    signal.signal(signal.SIGINT, request_shutdown)
    signal.signal(signal.SIGTERM, request_shutdown)

    lock_connection = engine.connect()
    lock_acquired = False

    try:
        lock_acquired = bool(
            lock_connection.execute(
                text("SELECT pg_try_advisory_lock(:lock_id)"),
                {"lock_id": ADVISORY_LOCK_ID},
            ).scalar_one()
        )
        lock_connection.commit()

        if not lock_acquired:
            logger.error(
                "Another booking expiration worker already holds the PostgreSQL advisory lock. Exiting."
            )
            return 1

        logger.info(
            "Booking expiration worker started; interval=%s seconds; batch_size=%s",
            POLL_INTERVAL_SECONDS,
            BATCH_SIZE,
        )

        while not shutdown_event.is_set():
            try:
                with SessionLocal() as db:
                    expired_count = expire_pending_bookings(
                        db,
                        batch_size=BATCH_SIZE,
                    )

                if expired_count:
                    logger.info(
                        "Expired %s pending booking(s) and released their reserved seats.",
                        expired_count,
                    )
            except Exception:
                logger.exception("Booking expiration execution failed.")

            shutdown_event.wait(POLL_INTERVAL_SECONDS)

        return 0

    except SQLAlchemyError:
        logger.exception("Could not acquire or maintain the PostgreSQL worker lock.")
        return 1

    finally:
        if lock_acquired:
            try:
                unlocked = lock_connection.execute(
                    text("SELECT pg_advisory_unlock(:lock_id)"),
                    {"lock_id": ADVISORY_LOCK_ID},
                ).scalar_one()
                lock_connection.commit()
                logger.info("PostgreSQL advisory lock released: %s", unlocked)
            except SQLAlchemyError:
                lock_connection.rollback()
                logger.exception("Failed to release PostgreSSQL advisory lock.")

        lock_connection.close()
        logger.info("Booking expiration worker stopped.")


if __name__ == "__main__":
    raise SystemExit(main())
