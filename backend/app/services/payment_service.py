"""
SmartTrip Ethiopia — Payment Service
=====================================

Business logic for electronic bus-ticket payments.

Supported methods:
    telebirr, cbe_birr, amole, bank_transfer, other

Responsibilities:
- Initiate payment attempts for bookings owned by the passenger.
- Enforce payment idempotency where supported by the database.
- Generate unique merchant references.
- Validate booking amount and currency on provider confirmation.
- Process duplicate provider callbacks safely.
- Confirm bookings only after trusted payment verification.
- Record payment failures and cancellations.
- Support payment status queries and refund bookkeeping.

Security rules:
- Never trust a payment-success claim from the Flutter application.
- Never accept mobile-money PINs, OTPs, or payment passwords.
- Verify provider signatures and transaction status in the integration layer.
- Do not log credentials, authorization headers, or payment secrets.
- Do not create or alter database tables in this service.
"""

from __future__ import annotations

import hashlib
import logging
import secrets
import string
from datetime import datetime, timezone
from decimal import Decimal, ROUND_HALF_UP
from typing import Any
from uuid import UUID

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.integrations.payment_provider import (
    PaymentInitiation,
    PaymentProviderError,
    PaymentVerificationError,
    ProviderPaymentStatus,
    get_payment_provider,
)
from app.models import Booking, Payment
from app.schemas import PaymentInitiateRequest
from app.services.booking_service import confirm_booking


logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

SUPPORTED_METHODS = frozenset(
    {
        "telebirr",
        "cbe_birr",
        "amole",
        "bank_transfer",
        "other",
    }
)

PAYMENT_STATUSES = frozenset(
    {
        "pending",
        "processing",
        "successful",
        "failed",
        "cancelled",
        "refunded",
        "partially_refunded",
    }
)

MONEY_PLACES = Decimal("0.01")
ZERO_MONEY = Decimal("0.00")


# ---------------------------------------------------------------------------
# Common helpers
# ---------------------------------------------------------------------------

def _now() -> datetime:
    return datetime.now(timezone.utc)


def _money(value: Any) -> Decimal:
    try:
        amount = Decimal(str(value))
    except Exception:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Invalid monetary amount.",
        ) from None

    if not amount.is_finite():
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Invalid monetary amount.",
        )

    return amount.quantize(MONEY_PLACES, rounding=ROUND_HALF_UP)


def _enum_value(value: Any) -> str:
    return str(getattr(value, "value", value)).strip().lower()


def _field(model: type, *names: str) -> Any:
    for name in names:
        if hasattr(model, name):
            return getattr(model, name)

    raise RuntimeError(
        f"{model.__name__} is missing a required field: "
        f"{', '.join(names)}"
    )


def _optional_field(model: type, *names: str) -> Any | None:
    for name in names:
        if hasattr(model, name):
            return getattr(model, name)

    return None


def _read(instance: Any, *names: str) -> Any:
    for name in names:
        if hasattr(instance, name):
            return getattr(instance, name)

    raise RuntimeError(
        f"{type(instance).__name__} is missing a required attribute: "
        f"{', '.join(names)}"
    )


def _read_optional(instance: Any, *names: str) -> Any | None:
    for name in names:
        if hasattr(instance, name):
            return getattr(instance, name)

    return None


def _write(instance: Any, value: Any, *names: str) -> None:
    for name in names:
        if hasattr(instance, name):
            setattr(instance, name, value)
            return

    raise RuntimeError(
        f"{type(instance).__name__} is missing a writable field: "
        f"{', '.join(names)}"
    )


def _status_member(model: type, value: str, *fields: str) -> Any:
    """Resolve a value to the Python enum member used by a mapped column."""
    for field_name in fields:
        if not hasattr(model, field_name):
            continue

        column = getattr(model, field_name).property.columns[0]
        enum_class = getattr(column.type, "enum_class", None)

        if enum_class is None:
            continue

        for member in enum_class:
            if _enum_value(member) == value.lower():
                return member

            if member.name.lower() == value.lower():
                return member

        raise RuntimeError(
            f"Unsupported enum value {value!r} for "
            f"{model.__name__}.{field_name}."
        )

    return value


def _http_error(
    code: int,
    message: str,
) -> HTTPException:
    return HTTPException(status_code=code, detail=message)


def _not_found() -> HTTPException:
    return _http_error(
        status.HTTP_404_NOT_FOUND,
        "Payment was not found.",
    )


def _conflict(message: str) -> HTTPException:
    return _http_error(status.HTTP_409_CONFLICT, message)


def _database_error() -> HTTPException:
    return _http_error(
        status.HTTP_503_SERVICE_UNAVAILABLE,
        "The payment service is temporarily unavailable.",
    )


def _rollback_raise(db: Session, error: HTTPException) -> None:
    db.rollback()
    raise error


def _generate_merchant_reference() -> str:
    alphabet = string.ascii_uppercase + string.digits
    random_part = "".join(
        secrets.choice(alphabet) for _ in range(16)
    )
    return f"STP-{random_part}"


def _fingerprint_idempotency_key(key: str) -> str:
    """
    Produce a deterministic digest for idempotency comparisons.

    If your database stores the original idempotency key, do not expose it
    in responses or logs. Prefer a dedicated unique idempotency-key column.
    """
    return hashlib.sha256(key.encode("utf-8")).hexdigest()


def _booking_status(booking: Booking) -> str:
    return _enum_value(
        _read(booking, "booking_status", "status")
    )


def _payment_status(payment: Payment) -> str:
    return _enum_value(
        _read(payment, "status", "payment_status")
    )


def _set_payment_status(payment: Payment, value: str) -> None:
    _write(
        payment,
        _status_member(Payment, value, "status", "payment_status"),
        "status",
        "payment_status",
    )


def _set_booking_status(booking: Booking, value: str) -> None:
    _write(
        booking,
        _status_member(
            Booking,
            value,
            "booking_status",
            "status",
        ),
        "booking_status",
        "status",
    )


def _payment_method(payload: PaymentInitiateRequest) -> str:
    method = _enum_value(payload.method)

    if method not in SUPPORTED_METHODS:
        raise _http_error(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "The selected payment method is not supported.",
        )

    return method


# ---------------------------------------------------------------------------
# Booking ownership and payment validation
# ---------------------------------------------------------------------------

def _lock_booking(
    db: Session,
    booking_id: UUID,
    user_id: UUID,
) -> Booking:
    statement = (
        select(Booking)
        .where(
            _field(Booking, "id") == booking_id,
            _field(Booking, "user_id") == user_id,
        )
        .with_for_update()
    )

    booking = db.scalar(statement)

    if booking is None:
        raise _http_error(
            status.HTTP_404_NOT_FOUND,
            "Booking was not found.",
        )

    return booking


def _validate_payable_booking(booking: Booking) -> None:
    booking_status = _booking_status(booking)

    if booking_status != "pending_payment":
        raise _conflict(
            "Only bookings awaiting payment can start a new payment."
        )

    expires_at = _read_optional(booking, "expires_at")

    if expires_at is not None:
        if expires_at.tzinfo is None:
            expires_at = expires_at.replace(tzinfo=timezone.utc)

        if expires_at <= _now():
            raise _conflict(
                "This booking has expired. Please create a new booking."
            )

    amount = _money(_read(booking, "total_amount"))

    if amount <= ZERO_MONEY:
        raise _conflict(
            "The booking amount must be greater than zero."
        )


def _validate_provider_amount(
    expected_amount: Decimal,
    received_amount: Any,
) -> None:
    actual = _money(received_amount)

    if actual != expected_amount:
        raise _conflict(
            "The verified payment amount does not match the booking amount."
        )


def _validate_provider_currency(
    expected_currency: str,
    received_currency: str,
) -> None:
    if expected_currency.strip().upper() != received_currency.strip().upper():
        raise _conflict(
            "The verified payment currency does not match the booking currency."
        )


# ---------------------------------------------------------------------------
# Idempotency
# ---------------------------------------------------------------------------

def _find_idempotent_payment(
    db: Session,
    user_id: UUID,
    idempotency_key: str,
) -> Payment | None:
    """
    Find a previous payment request with the same idempotency key.

    The existing Payment model must contain an idempotency_key field for
    this lookup to work. A unique database constraint is also required
    for reliable protection under concurrent requests.
    """
    key_column = _optional_field(Payment, "idempotency_key")

    if key_column is None:
        raise RuntimeError(
            "Payment.idempotency_key is not mapped. "
            "Idempotent payment creation requires a database-supported "
            "idempotency key."
        )

    statement = (
        select(Payment)
        .where(
            key_column == idempotency_key,
            _field(Payment, "user_id") == user_id,
        )
        .with_for_update()
    )

    return db.scalar(statement)


# ---------------------------------------------------------------------------
# Initiate a payment attempt
# ---------------------------------------------------------------------------

def initiate_payment(
    db: Session,
    user_id: UUID,
    payload: PaymentInitiateRequest,
) -> Payment:
    """
    Create a payment attempt for a booking owned by the authenticated user.

    This function creates a pending payment record. It does not itself call
    Telebirr, CBE Birr, Amole, or a bank. The router/integration layer must
    start the provider checkout and safely persist the provider response.

    The idempotency key is required so retrying a network request does not
    create multiple payment attempts.
    """
    idempotency_key = str(payload.idempotency_key).strip()

    if not 8 <= len(idempotency_key) <= 128:
        raise _http_error(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "The idempotency key must contain 8 to 128 characters.",
        )

    method = _payment_method(payload)

    try:
        previous = _find_idempotent_payment(
            db,
            user_id,
            idempotency_key,
        )

        if previous is not None:
            if (
                str(_read(previous, "booking_id"))
                != str(payload.booking_id)
            ):
                raise _conflict(
                    "This idempotency key has already been used for "
                    "another booking."
                )

            if _enum_value(_read(previous, "method", "payment_method")) != method:
                raise _conflict(
                    "This idempotency key has already been used with "
                    "another payment method."
                )

            return previous

        booking = _lock_booking(
            db,
            UUID(str(payload.booking_id)),
            user_id,
        )

        _validate_payable_booking(booking)

        booking_id = _read(booking, "id")
        amount = _money(_read(booking, "total_amount"))
        currency = str(_read(booking, "currency")).upper()

        # Provider names and merchant references are stored separately.
        # The payment adapter will later attach the real provider transaction.
        provider_name = method
        merchant_reference = _generate_merchant_reference()

        payment = Payment(
            booking_id=booking_id,
            user_id=user_id,
            method=_status_member(
                Payment,
                method,
                "method",
                "payment_method",
            ),
            provider_name=provider_name,
            provider_transaction_id=None,
            merchant_reference=merchant_reference,
            idempotency_key=idempotency_key,
            amount=amount,
            currency=currency,
            status=_status_member(
                Payment,
                "pending",
                "status",
                "payment_status",
            ),
            initiated_at=_now(),
        )

        db.add(payment)
        db.commit()
        db.refresh(payment)

        return payment

    except HTTPException:
        db.rollback()
        raise

    except IntegrityError:
        db.rollback()

        # Another request may have won the unique-key race. Re-query after
        # rollback and return that payment if it matches this request.
        try:
            existing = _find_idempotent_payment(
                db,
                user_id,
                idempotency_key,
            )

            if (
                existing is not None
                and str(_read(existing, "booking_id"))
                == str(payload.booking_id)
                and _enum_value(
                    _read(existing, "method", "payment_method")
                ) == method
            ):
                return existing
        except SQLAlchemyError:
            db.rollback()

        raise _conflict(
            "A conflicting payment request already exists. "
            "Retry using the same idempotency key."
        ) from None

    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None


# ---------------------------------------------------------------------------
# Provider-backed checkout initiation & server-side verification
# ---------------------------------------------------------------------------

async def initiate_gateway_checkout(
    db: Session,
    user_id: UUID,
    payload: PaymentInitiateRequest,
    *,
    customer_phone: str | None = None,
    return_url: str | None = None,
) -> tuple[Payment, PaymentInitiation]:
    """
    Create or retrieve an idempotent Payment record and start checkout
    with the configured Ethiopian bank/wallet provider adapter.
    """
    payment = initiate_payment(db, user_id, payload)

    method = _enum_value(_read(payment, "method", "payment_method"))
    merchant_reference = str(_read(payment, "merchant_reference"))
    amount = _money(_read(payment, "amount"))
    currency = str(_read(payment, "currency")).upper()
    payment_id = UUID(str(_read(payment, "id")))

    provider = get_payment_provider(method)

    try:
        initiation = await provider.initiate(
            merchant_reference=merchant_reference,
            amount=amount,
            currency=currency,
            customer_phone=customer_phone,
            return_url=return_url,
        )
    except PaymentProviderError as exc:
        logger.warning(
            "Provider initiation failed for payment_id=%s method=%s",
            payment_id,
            method,
        )
        raise _http_error(
            status.HTTP_502_BAD_GATEWAY,
            str(exc) or "Unable to start payment checkout.",
        ) from None

    updated = record_provider_initiation(
        db,
        payment_id,
        provider_transaction_id=initiation.provider_transaction_id,
        provider_status=initiation.status.value,
    )
    return updated, initiation


async def verify_and_complete_payment(
    db: Session,
    *,
    merchant_reference: str,
    provider_transaction_id: str | None = None,
) -> Payment:
    """
    Independently verify a payment with the configured provider adapter
    before marking it successful and confirming the booking.
    """
    payment = get_payment_by_reference(db, merchant_reference)
    method = _enum_value(_read(payment, "method", "payment_method"))
    ref = str(_read(payment, "merchant_reference"))
    tx_id = (
        provider_transaction_id.strip()
        if provider_transaction_id and provider_transaction_id.strip()
        else _read_optional(payment, "provider_transaction_id")
    )

    provider = get_payment_provider(method)

    try:
        verified = await provider.verify(
            merchant_reference=ref,
            provider_transaction_id=tx_id,
        )
    except PaymentVerificationError as exc:
        logger.info(
            "Payment not yet verified as successful for ref=%s method=%s",
            ref,
            method,
        )
        raise _conflict(
            str(exc) or "Payment has not been verified as completed."
        ) from None
    except PaymentProviderError as exc:
        logger.warning(
            "Provider verification error for ref=%s method=%s",
            ref,
            method,
        )
        raise _http_error(
            status.HTTP_502_BAD_GATEWAY,
            str(exc) or "Unable to verify payment with provider.",
        ) from None

    if verified.status == ProviderPaymentStatus.SUCCESSFUL:
        return mark_payment_successful(
            db,
            merchant_reference=verified.merchant_reference,
            provider_transaction_id=verified.provider_transaction_id,
            verified_amount=verified.amount,
            verified_currency=verified.currency,
        )

    if verified.status in {
        ProviderPaymentStatus.FAILED,
        ProviderPaymentStatus.CANCELLED,
        ProviderPaymentStatus.PROCESSING,
    }:
        return mark_payment_unsuccessful(
            db,
            merchant_reference=verified.merchant_reference,
            outcome=verified.status.value,
            provider_transaction_id=verified.provider_transaction_id,
        )

    raise _conflict(
        f"Unhandled verified payment status: {verified.status.value}."
    )


# ---------------------------------------------------------------------------
# Attach a trusted provider initiation response
# ---------------------------------------------------------------------------

def record_provider_initiation(
    db: Session,
    payment_id: UUID,
    *,
    provider_transaction_id: str | None,
    provider_status: str,
) -> Payment:
    """
    Persist the result returned by the server-side provider adapter.

    The caller must only supply values returned by the trusted backend
    integration—not values supplied directly by the mobile application.
    """
    normalized_status = provider_status.strip().lower()

    if normalized_status not in {"pending", "processing", "failed", "cancelled"}:
        raise _http_error(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Unsupported provider initiation status.",
        )

    try:
        payment = db.scalar(
            select(Payment)
            .where(_field(Payment, "id") == payment_id)
            .with_for_update()
        )

        if payment is None:
            raise _not_found()

        current = _payment_status(payment)

        if current in {"successful", "refunded", "partially_refunded"}:
            raise _conflict(
                "A completed payment cannot be overwritten by an "
                "initiation response."
            )

        if provider_transaction_id:
            transaction_column = _optional_field(
                Payment,
                "provider_transaction_id",
            )

            if transaction_column is not None:
                _write(
                    payment,
                    provider_transaction_id,
                    "provider_transaction_id",
                )

        _set_payment_status(payment, normalized_status)

        db.commit()
        db.refresh(payment)

        return payment

    except HTTPException:
        db.rollback()
        raise
    except IntegrityError:
        db.rollback()
        raise _conflict(
            "The provider transaction identifier is already in use."
        ) from None
    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None


# ---------------------------------------------------------------------------
# Payment retrieval and status
# ---------------------------------------------------------------------------

def get_payment(
    db: Session,
    payment_id: UUID,
    user_id: UUID,
) -> Payment:
    """Retrieve a payment belonging to the authenticated user."""
    try:
        statement = select(Payment).where(
            _field(Payment, "id") == payment_id,
            _field(Payment, "user_id") == user_id,
        )

        payment = db.scalar(statement)

        if payment is None:
            raise _not_found()

        return payment

    except HTTPException:
        raise
    except SQLAlchemyError:
        raise _database_error() from None


def get_payment_by_reference(
    db: Session,
    merchant_reference: str,
) -> Payment:
    """
    Look up a payment by merchant reference.

    Use only from trusted backend integrations. Do not expose this lookup
    as an unauthenticated public endpoint.
    """
    try:
        statement = select(Payment).where(
            _field(Payment, "merchant_reference")
            == merchant_reference.strip()
        )

        payment = db.scalar(statement)

        if payment is None:
            raise _not_found()

        return payment

    except HTTPException:
        raise
    except SQLAlchemyError:
        raise _database_error() from None


# ---------------------------------------------------------------------------
# Process a verified successful payment
# ---------------------------------------------------------------------------

def mark_payment_successful(
    db: Session,
    *,
    merchant_reference: str,
    provider_transaction_id: str,
    verified_amount: Decimal,
    verified_currency: str,
) -> Payment:
    """
    Record a successful payment after provider verification.

    Call this only after payment_provider.py has verified the provider
    signature or authenticated server-to-server status response.

    The provider adapter must establish that the transaction really belongs
    to this merchant reference. Never call this from a Flutter request that
    merely claims that payment succeeded.
    """
    if not provider_transaction_id.strip():
        raise _http_error(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "A provider transaction ID is required.",
        )

    try:
        payment = db.scalar(
            select(Payment)
            .where(
                _field(Payment, "merchant_reference")
                == merchant_reference.strip()
            )
            .with_for_update()
        )

        if payment is None:
            raise _not_found()

        current_status = _payment_status(payment)

        # Idempotent duplicate success callback.
        if current_status == "successful":
            existing_transaction = _read_optional(
                payment,
                "provider_transaction_id",
            )

            if (
                existing_transaction
                and existing_transaction != provider_transaction_id
            ):
                raise _conflict(
                    "The payment reference is associated with a different "
                    "provider transaction."
                )

            return payment

        if current_status not in {"pending", "processing"}:
            raise _conflict(
                "This payment is not eligible for successful completion."
            )

        expected_amount = _money(_read(payment, "amount"))
        expected_currency = str(_read(payment, "currency")).upper()

        _validate_provider_amount(expected_amount, verified_amount)
        _validate_provider_currency(
            expected_currency,
            verified_currency,
        )

        _write(
            payment,
            provider_transaction_id.strip(),
            "provider_transaction_id",
        )

        _set_payment_status(payment, "successful")

        completed_at_field = _optional_field(Payment, "completed_at")

        if completed_at_field is not None:
            _write(payment, _now(), "completed_at")

        booking_id = UUID(str(_read(payment, "booking_id")))

        # Persist payment success before invoking booking confirmation.
        # The payment callback must be retryable if confirmation fails.
        db.commit()
        db.refresh(payment)

    except HTTPException:
        db.rollback()
        raise
    except IntegrityError:
        db.rollback()
        raise _conflict(
            "The provider transaction identifier is already associated "
            "with another payment."
        ) from None
    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None

    # Separate transaction boundary: if booking confirmation fails, the
    # successful payment remains recorded and can be reconciled safely.
    try:
        confirm_booking(db, booking_id)
    except HTTPException:
        # Do not reverse a verified payment automatically. The payment is
        # successful and needs a reconciliation/retry workflow.
        raise

    return payment


# ---------------------------------------------------------------------------
# Process verified unsuccessful outcomes
# ---------------------------------------------------------------------------

def mark_payment_unsuccessful(
    db: Session,
    *,
    merchant_reference: str,
    outcome: str,
    provider_transaction_id: str | None = None,
) -> Payment:
    """
    Record a provider-verified failed or cancelled outcome.

    This function must not be called with an unverified mobile-app result.
    """
    normalized_outcome = outcome.strip().lower()

    if normalized_outcome not in {"failed", "cancelled", "processing"}:
        raise _http_error(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "Unsupported payment outcome.",
        )

    try:
        payment = db.scalar(
            select(Payment)
            .where(
                _field(Payment, "merchant_reference")
                == merchant_reference.strip()
            )
            .with_for_update()
        )

        if payment is None:
            raise _not_found()

        current = _payment_status(payment)

        if current == "successful":
            raise _conflict(
                "A successful payment cannot be changed by a failure callback."
            )

        if current in {"refunded", "partially_refunded"}:
            raise _conflict(
                "A refunded payment cannot be changed by this callback."
            )

        if provider_transaction_id:
            _write(
                payment,
                provider_transaction_id,
                "provider_transaction_id",
            )

        _set_payment_status(payment, normalized_outcome)

        db.commit()
        db.refresh(payment)

        return payment

    except HTTPException:
        db.rollback()
        raise
    except IntegrityError:
        db.rollback()
        raise _conflict(
            "The provider transaction identifier is already in use."
        ) from None
    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None


# ---------------------------------------------------------------------------
# Refund bookkeeping
# ---------------------------------------------------------------------------

def record_verified_refund(
    db: Session,
    *,
    payment_id: UUID,
    refunded_amount: Decimal,
) -> Payment:
    """
    Record a refund only after the payment provider confirms it.

    This function updates payment status and amount bookkeeping only if
    the existing Payment model contains a refunded_amount column.

    A production refund workflow should also create an immutable refund
    record, store the provider refund reference, and enforce idempotency.
    """
    refund_amount = _money(refunded_amount)

    if refund_amount <= ZERO_MONEY:
        raise _http_error(
            status.HTTP_422_UNPROCESSABLE_ENTITY,
            "The refund amount must be greater than zero.",
        )

    refunded_column = _optional_field(Payment, "refunded_amount")

    if refunded_column is None:
        raise _http_error(
            status.HTTP_501_NOT_IMPLEMENTED,
            "Refund recording requires a persisted refunded_amount field "
            "or a dedicated refund model.",
        )

    try:
        payment = db.scalar(
            select(Payment)
            .where(_field(Payment, "id") == payment_id)
            .with_for_update()
        )

        if payment is None:
            raise _not_found()

        current_status = _payment_status(payment)

        if current_status not in {"successful", "partially_refunded"}:
            raise _conflict(
                "Only successful or partially refunded payments can "
                "receive an additional refund."
            )

        original_amount = _money(_read(payment, "amount"))
        previous_refunded = _money(
            _read_optional(payment, "refunded_amount") or ZERO_MONEY
        )

        new_refunded_total = _money(previous_refunded + refund_amount)

        if new_refunded_total > original_amount:
            raise _conflict(
                "The total refund cannot exceed the original payment."
            )

        _write(payment, new_refunded_total, "refunded_amount")

        new_status = (
            "refunded"
            if new_refunded_total == original_amount
            else "partially_refunded"
        )

        _set_payment_status(payment, new_status)

        db.commit()
        db.refresh(payment)

        return payment

    except HTTPException:
        db.rollback()
        raise
    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None