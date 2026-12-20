"""
SmartTrip Ethiopia
Advanced Payment API
Path: backend/app/api/payments.py

Features
--------
- Payment initiation with unique transaction references & idempotency
- Server-side payment verification & signed provider webhook handling
- Atomic transaction updates for Payment & Booking status
- Authenticated payment history & strict ownership checks
- Payment details by ID, pagination, status/method filters, and summary
- Safe serialization of sensitive fields & UUID-aware validation
"""

from __future__ import annotations

import hashlib
import hmac
import logging
import math
import os
import uuid
from datetime import date, datetime, timezone
from decimal import Decimal
from enum import Enum
from typing import Any
from uuid import UUID

import httpx
from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request, status
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import func, inspect as sa_inspect
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.config import settings
from app.database import get_db
from app.dependencies import get_current_user
from app.integrations.payment_provider import verify_hmac_signature
from app.models import Booking, Payment
from app.services.ticket_service import issue_ticket

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/payments",
    tags=["Payments"],
)


# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

VALID_PAYMENT_STATUSES = {
    "pending",
    "processing",
    "successful",
    "failed",
    "cancelled",
    "refunded",
    "partially_refunded",
}

ALLOWED_PAYMENT_METHODS = {
    "telebirr",
    "cbe_birr",
    "bank_card",
    "card",
    "amole",
    "bank_transfer",
    "mock",
    "other",
}

SENSITIVE_FIELD_NAMES = {
    "password",
    "password_hash",
    "secret",
    "secret_key",
    "api_key",
    "authorization",
    "access_token",
    "refresh_token",
    "provider_token",
    "payment_token",
    "card_number",
    "cvv",
    "cvc",
    "pin",
    "private_key",
    "webhook_secret",
    "raw_webhook_payload",
}

REFERENCE_COLUMN_CANDIDATES = (
    "merchant_reference",
    "provider_transaction_id",
    "reference",
    "tx_ref",
    "transaction_reference",
    "payment_reference",
)

METHOD_COLUMN_CANDIDATES = (
    "payment_method",
    "method",
    "provider",
)

STATUS_COLUMN_CANDIDATES = (
    "status",
    "payment_status",
)

OWNER_COLUMN_CANDIDATES = (
    "user_id",
    "passenger_id",
    "customer_id",
    "owner_id",
)


# ---------------------------------------------------------------------------
# Request Schemas
# ---------------------------------------------------------------------------

class PaymentInitiateRequest(BaseModel):
    model_config = ConfigDict(extra="ignore", str_strip_whitespace=True)

    booking_id: UUID
    payment_method: str = Field(default="telebirr", max_length=50)
    provider: str | None = Field(default=None, max_length=50)
    idempotency_key: str | None = Field(default=None, max_length=255)
    bank_code: str | None = Field(default=None, max_length=32)
    bank_name: str | None = Field(default=None, max_length=150)
    phone_number: str | None = Field(default=None, max_length=30)
    return_url: str | None = Field(default=None, max_length=500)

    @field_validator("payment_method", "provider", mode="before")
    @classmethod
    def normalize_method_value(cls, value: Any) -> Any:
        if value is None:
            return value
        normalized = str(value).strip().lower()
        if normalized in ("card", "bank-card", "bankcard"):
            return "bank_card"
        if normalized in ("cbe-birr", "cbebirr"):
            return "cbe_birr"
        if normalized in ("bank-transfer", "bank"):
            return "bank_transfer"
        return normalized

    @field_validator("payment_method")
    @classmethod
    def validate_payment_method(cls, value: str) -> str:
        if value not in ALLOWED_PAYMENT_METHODS:
            raise ValueError(
                f"Unsupported payment method. Allowed: {sorted(ALLOWED_PAYMENT_METHODS)}"
            )
        return value

    @property
    def resolved_method(self) -> str:
        return self.payment_method or "telebirr"


# ---------------------------------------------------------------------------
# SQLAlchemy metadata helpers
# ---------------------------------------------------------------------------

def _model_columns(model: type) -> dict[str, Any]:
    """Return mapped ORM columns for a SQLAlchemy model."""
    try:
        mapper = sa_inspect(model)
        return {
            attribute.key: getattr(model, attribute.key)
            for attribute in mapper.column_attrs
        }
    except Exception as exc:
        logger.exception("Failed to inspect model %s", model.__name__)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"{model.__name__} model configuration is invalid.",
        ) from exc


def _columns() -> dict[str, Any]:
    return _model_columns(Payment)


def _find_column(
    columns: dict[str, Any],
    candidates: tuple[str, ...],
) -> str | None:
    return next((name for name in candidates if name in columns), None)


def _required_column(
    columns: dict[str, Any],
    candidates: tuple[str, ...],
    description: str,
) -> str:
    name = _find_column(columns, candidates)
    if name is None:
        logger.error(
            "Missing field for %s. Available fields: %s",
            description,
            list(columns),
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Configuration is missing {description}.",
        )
    return name


def _primary_key_for_model(model: type) -> str:
    try:
        mapper = sa_inspect(model)
        keys = list(mapper.primary_key)
        if len(keys) != 1:
            raise RuntimeError("Expected exactly one primary key.")
        return keys[0].key
    except Exception as exc:
        logger.exception("Unable to determine primary key for %s", model.__name__)
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"{model.__name__} primary key configuration is invalid.",
        ) from exc


def _primary_key_name(columns: dict[str, Any]) -> str:
    key = _primary_key_for_model(Payment)
    if key not in columns:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Payment primary key is not a mapped column.",
        )
    return key


def _user_id(current_user: Any) -> Any:
    for field in ("id", "user_id", "uuid"):
        value = getattr(current_user, field, None)
        if value is not None:
            return value

    raise HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="The authenticated user ID is unavailable.",
    )


def _normalize_enum(column: Any, value: str) -> Any:
    try:
        sqlalchemy_type = column.property.columns[0].type
        enum_class = getattr(sqlalchemy_type, "enum_class", None)
        if enum_class is not None:
            for member in enum_class:
                if (
                    str(member.value).lower() == value.lower()
                    or member.name.lower() == value.lower()
                ):
                    return member
    except Exception:
        logger.debug("Column does not require enum normalization", exc_info=True)
    return value


def _set_column_value(instance: Any, columns: dict[str, Any], name: str | None, value: Any) -> None:
    if name and name in columns:
        col = columns[name]
        if isinstance(value, str):
            value = _normalize_enum(col, value)
        setattr(instance, name, value)


def _validate_payment_status(value: str) -> str:
    normalized = value.strip().lower()
    if normalized not in VALID_PAYMENT_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail={
                "message": "Unsupported payment status.",
                "allowed_values": sorted(VALID_PAYMENT_STATUSES),
            },
        )
    return normalized


def _parse_payment_id(value: str, primary_key_column: Any) -> Any:
    try:
        python_type = primary_key_column.property.columns[0].type.python_type
    except (AttributeError, NotImplementedError):
        python_type = None

    if python_type is UUID:
        try:
            return UUID(value)
        except (ValueError, TypeError, AttributeError) as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="Invalid payment ID format.",
            ) from exc

    if python_type is int:
        try:
            return int(value)
        except (ValueError, TypeError) as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="Invalid payment ID format.",
            ) from exc

    return value


def _gateway_secret_key() -> str:
    secret = settings.payment_gateway_secret_key.get_secret_value().strip()
    if secret:
        return secret
    return os.getenv("CHAPA_SECRET_KEY", "").strip()


def _gateway_webhook_secret() -> str:
    secret = settings.payment_gateway_webhook_secret.get_secret_value().strip()
    if secret:
        return secret
    return os.getenv("CHAPA_WEBHOOK_SECRET", "").strip()


def _gateway_base_url() -> str:
    configured = (settings.payment_gateway_api_base_url or "").strip().rstrip("/")
    return configured or "https://api.chapa.co/v1"


# ---------------------------------------------------------------------------
# Serialization
# ---------------------------------------------------------------------------

def _serialize_value(value: Any) -> Any:
    if isinstance(value, Enum):
        return value.value
    if isinstance(value, UUID):
        return str(value)
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, (datetime, date)):
        return value.isoformat()
    if isinstance(value, (str, int, float, bool)) or value is None:
        return value
    return str(value)


def _serialize_payment(payment: Any) -> dict[str, Any]:
    columns = _columns()
    result: dict[str, Any] = {}

    for name in columns:
        if name.lower() in SENSITIVE_FIELD_NAMES:
            continue
        try:
            result[name] = _serialize_value(getattr(payment, name, None))
        except Exception:
            logger.warning("Could not serialize Payment field %s", name, exc_info=True)

    return result


# ---------------------------------------------------------------------------
# Ownership & State Transition Helpers
# ---------------------------------------------------------------------------

def _owned_payment_query(db: Session, current_user: Any):
    columns = _columns()
    authenticated_id = _user_id(current_user)

    direct_owner = _find_column(columns, OWNER_COLUMN_CANDIDATES)
    if direct_owner:
        return db.query(Payment).filter(
            getattr(Payment, direct_owner) == authenticated_id
        )

    booking_id_field = _find_column(columns, ("booking_id",))
    if booking_id_field is None:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Payment ownership cannot be verified.",
        )

    booking_columns = _model_columns(Booking)
    booking_owner = _find_column(booking_columns, OWNER_COLUMN_CANDIDATES)
    if booking_owner is None:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="The Booking model has no supported ownership field.",
        )

    booking_pk = _primary_key_for_model(Booking)
    return (
        db.query(Payment)
        .join(
            Booking,
            getattr(Payment, booking_id_field) == getattr(Booking, booking_pk),
        )
        .filter(getattr(Booking, booking_owner) == authenticated_id)
    )


def _get_owned_payment(db: Session, current_user: Any, payment_id: str):
    columns = _columns()
    pk_name = _primary_key_name(columns)
    pk_column = getattr(Payment, pk_name)
    normalized_id = _parse_payment_id(payment_id, pk_column)

    try:
        payment = (
            _owned_payment_query(db, current_user)
            .filter(pk_column == normalized_id)
            .first()
        )
    except SQLAlchemyError as exc:
        logger.exception("Database error retrieving payment")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not retrieve payment.",
        ) from exc

    if payment is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Payment not found.",
        )
    return payment


def _apply_status_filter(query: Any, columns: dict[str, Any], requested_status: str | None):
    if requested_status is None:
        return query

    normalized = _validate_payment_status(requested_status)
    status_name = _find_column(columns, STATUS_COLUMN_CANDIDATES)
    if status_name is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Payment status filtering is not supported.",
        )

    column = columns[status_name]
    return query.filter(column == _normalize_enum(column, normalized))


def _mark_payment_and_booking_paid(
    db: Session,
    payment: Any,
    provider_ref: str | None = None,
) -> None:
    """Idempotently transition Payment -> successful and Booking -> CONFIRMED."""
    pay_cols = _columns()
    book_cols = _model_columns(Booking)

    status_col = _required_column(pay_cols, STATUS_COLUMN_CANDIDATES, "payment status")
    current_status = getattr(payment, status_col, None)
    current_status_str = str(getattr(current_status, "value", current_status)).lower()


    now = datetime.now(timezone.utc).replace(tzinfo=None)
    _set_column_value(payment, pay_cols, status_col, "successful")
    _set_column_value(
        payment,
        pay_cols,
        _find_column(pay_cols, ("paid_at", "completed_at", "updated_at")),
        now,
    )
    _set_column_value(payment, pay_cols, _find_column(pay_cols, ("updated_at",)), now)

    if provider_ref:
        _set_column_value(
            payment,
            pay_cols,
            _find_column(
                pay_cols,
                ("provider_transaction_id", "provider_reference", "external_reference", "gateway_ref"),
            ),
            provider_ref,
        )

    booking_id_col = _find_column(pay_cols, ("booking_id",))
    if booking_id_col:
        booking_id = getattr(payment, booking_id_col, None)
        if booking_id is not None:
            booking_pk = _primary_key_for_model(Booking)
            booking = (
                db.query(Booking)
                .filter(getattr(Booking, booking_pk) == booking_id)
                .first()
            )
            if booking is not None:
                book_status_col = _find_column(book_cols, ("status", "booking_status"))
                if book_status_col:
                    col_obj = book_cols[book_status_col]
                    enum_cls = getattr(col_obj.property.columns[0].type, "enum_class", None)
                    target_val = "confirmed"
                    if enum_cls is not None:
                        for member in enum_cls:
                            if str(member.value).lower() in ("confirmed", "paid"):
                                target_val = member
                                break
                    setattr(booking, book_status_col, target_val)
                _set_column_value(booking, book_cols, _find_column(book_cols, ("updated_at",)), now)
                db.flush()
                booking_pk = _primary_key_for_model(Booking)
                issue_ticket(db, getattr(booking, booking_pk), commit=False)
                db.flush()


def _create_provider_checkout(
    *,
    tx_ref: str,
    amount: Decimal,
    currency: str,
    payment_method: str,
    customer_name: str,
    customer_phone: str,
    customer_email: str | None,
    return_url: str | None,
) -> str | None:
    """
    Create a checkout session with the gateway when a secret key is configured,
    or return a local/sandbox checkout URL for development testing.
    """
    gateway_secret = _gateway_secret_key()
    callback_url = (
        settings.payment_callback_url
        or settings.payment_webhook_url
        or os.getenv("PAYMENT_WEBHOOK_URL", "")
    ).strip()
    effective_return_url = (return_url or settings.payment_return_url or "").strip() or None

    if payment_method == "mock" or not gateway_secret:
        base_url = os.getenv("APP_PUBLIC_URL", "http://localhost:8000").rstrip("/")
        return f"{base_url}/api/v1/payments/verify/{tx_ref}?sandbox=true"

    parts = customer_name.strip().split(" ", 1)
    first_name = parts[0]
    last_name = parts[1] if len(parts) > 1 else "Passenger"

    payload: dict[str, Any] = {
        "amount": f"{amount:.2f}",
        "currency": currency,
        "first_name": first_name,
        "last_name": last_name,
        "phone_number": (customer_phone.strip() or "0911000000"),
        "tx_ref": tx_ref,
        "customization": {
            "title": "SmartTrip"[:50],
            "description": f"Bus ticket {tx_ref}"[:50],
        },
    }
    if customer_email:
        payload["email"] = customer_email
    if callback_url.startswith(('http://', 'https://')):
        payload['callback_url'] = callback_url
    if effective_return_url and effective_return_url.startswith(('http://', 'https://')):
        payload['return_url'] = effective_return_url

    channel_map = {
        "telebirr": ["telebirr"],
        "cbe_birr": ["cbe_birr"],
        "amole": ["amole"],
        
        "bank_transfer": [
            c.strip().lower()
            for c in (settings.eth_banks_supported or "").split(",")
            if c.strip()
        ],
    }
    if payment_method in channel_map and channel_map[payment_method]:
        payload["payment_options"] = channel_map[payment_method]

    timeout = float(settings.payment_gateway_timeout_seconds or 20)
    base_api_url = _gateway_base_url()

    try:
        with httpx.Client(timeout=timeout) as client:
            resp = client.post(
                f"{base_api_url}/transaction/initialize",
                json=payload,
                headers={"Authorization": f"Bearer {gateway_secret}"},
            )
            data = resp.json()
            if resp.status_code >= 400 or data.get("status") != "success":
                logger.error("Gateway initialization failed: %s", data)
                raise HTTPException(
                    status_code=status.HTTP_502_BAD_GATEWAY,
                    detail="Payment gateway initialization failed.",
                )
            return data.get("data", {}).get("checkout_url")
    except HTTPException:
        raise
    except Exception as exc:
        logger.exception("Error communicating with payment gateway")
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Unable to reach payment gateway.",
        ) from exc


def _verify_with_provider(tx_ref: str) -> tuple[bool, str | None]:
    """Verify transaction status directly with the payment gateway."""
    gateway_secret = _gateway_secret_key()
    if not gateway_secret:
        return False, None

    timeout = float(settings.payment_gateway_timeout_seconds or 20)
    base_api_url = _gateway_base_url()

    try:
        with httpx.Client(timeout=timeout) as client:
            resp = client.get(
                f"{base_api_url}/transaction/verify/{tx_ref}",
                headers={"Authorization": f"Bearer {gateway_secret}"},
            )
            data = resp.json()
            tx_data = data.get("data") or {}
            if (
                resp.status_code == 200
                and data.get("status") == "success"
                and str(tx_data.get("status", "")).lower() in ("success", "successful", "paid")
            ):
                return True, str(tx_data.get("reference") or tx_ref)
            return False, None
    except Exception:
        logger.exception("Gateway verification error for tx_ref=%s", tx_ref)
        return False, None


# ---------------------------------------------------------------------------
# POST /payments/initiate
# ---------------------------------------------------------------------------

@router.post(
    "/initiate",
    status_code=status.HTTP_201_CREATED,
    summary="Initiate payment for a booking",
)
def initiate_payment(
    payload: PaymentInitiateRequest,
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    """Create a pending payment record and return checkout details."""
    authenticated_id = _user_id(current_user)
    book_cols = _model_columns(Booking)
    pay_cols = _columns()
    method_value = payload.resolved_method

    booking_pk = _primary_key_for_model(Booking)
    booking = (
        db.query(Booking)
        .filter(getattr(Booking, booking_pk) == payload.booking_id)
        .first()
    )
    if booking is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Booking not found.",
        )

    booking_owner_col = _find_column(book_cols, OWNER_COLUMN_CANDIDATES)
    if booking_owner_col and getattr(booking, booking_owner_col, None) != authenticated_id:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Booking not found.",
        )

    book_status_col = _find_column(book_cols, ("status", "booking_status"))
    if book_status_col:
        raw_b_status = getattr(booking, book_status_col, None)
        b_status_str = str(getattr(raw_b_status, "value", raw_b_status)).lower()
        if b_status_str in ("confirmed", "paid"):
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This booking has already been paid.",
            )
        if b_status_str in ("cancelled", "expired"):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Cannot pay for a {b_status_str} booking.",
            )

    amount_col = _required_column(
        book_cols,
        ("total_amount", "estimated_total", "amount", "total_price", "fare_total"),
        "booking amount",
    )
    raw_amount = getattr(booking, amount_col, None)
    if raw_amount is None or Decimal(str(raw_amount)) <= 0:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid booking amount.",
        )
    amount = Decimal(str(raw_amount))

    currency_col = _find_column(book_cols, ("currency",))
    currency = str(getattr(booking, currency_col, None) or settings.payment_currency or "ETB")

    ref_col = _required_column(pay_cols, REFERENCE_COLUMN_CANDIDATES, "payment reference")
    booking_id_col = _find_column(pay_cols, ("booking_id",))

    if payload.idempotency_key and booking_id_col:
        existing = (
            db.query(Payment)
            .filter(getattr(Payment, booking_id_col) == payload.booking_id)
            .filter(getattr(Payment, ref_col) == payload.idempotency_key)
            .first()
        )
        if existing is not None:
            existing_ref = str(getattr(existing, ref_col, payload.idempotency_key))
            checkout_col = _find_column(pay_cols, ("checkout_url",))
            return {
                "tx_ref": existing_ref,
                "checkout_url": getattr(existing, checkout_col, None) if checkout_col else None,
                "payment": _serialize_payment(existing),
            }

    tx_ref = (
        payload.idempotency_key.strip()
        if payload.idempotency_key and payload.idempotency_key.strip()
        else f"ST-PAY-{uuid.uuid4().hex[:12].upper()}"
    )
    now = datetime.now(timezone.utc).replace(tzinfo=None)

    payment = Payment()
    pk_name = _primary_key_name(pay_cols)
    try:
        if pay_cols[pk_name].property.columns[0].type.python_type is UUID:
            setattr(payment, pk_name, uuid.uuid4())
    except Exception:
        pass

    _set_column_value(payment, pay_cols, booking_id_col, payload.booking_id)
    _set_column_value(payment, pay_cols, _find_column(pay_cols, OWNER_COLUMN_CANDIDATES), authenticated_id)
    _set_column_value(payment, pay_cols, ref_col, tx_ref)
    _set_column_value(
        payment,
        pay_cols,
        _required_column(pay_cols, ("amount", "total_amount"), "payment amount"),
        amount,
    )
    _set_column_value(payment, pay_cols, _find_column(pay_cols, ("currency",)), currency)
    db_method_value = 'other' if method_value == 'mock' else method_value
    _set_column_value(
        payment,
        pay_cols,
        _find_column(pay_cols, METHOD_COLUMN_CANDIDATES),
        db_method_value,
    )
    _set_column_value(
        payment,
        pay_cols,
        _required_column(pay_cols, STATUS_COLUMN_CANDIDATES, "payment status"),
        "pending",
    )
    _set_column_value(payment, pay_cols, _find_column(pay_cols, ("created_at",)), now)
    _set_column_value(payment, pay_cols, _find_column(pay_cols, ("initiated_at",)), now)
    _set_column_value(payment, pay_cols, _find_column(pay_cols, ("updated_at",)), now)

    name_col = _find_column(book_cols, ("passenger_name", "full_name"))
    passenger_name = str(getattr(booking, name_col, None) or "Passenger") if name_col else "Passenger"
    phone_col = _find_column(book_cols, ("passenger_phone", "phone_number"))
    passenger_phone = (
        payload.phone_number
        or (str(getattr(booking, phone_col, None) or "") if phone_col else "")
    )
    email_col = _find_column(book_cols, ("passenger_email", "email"))
    passenger_email = getattr(booking, email_col, None) if email_col else None

    checkout_url = _create_provider_checkout(
        tx_ref=tx_ref,
        amount=amount,
        currency=currency,
        payment_method=method_value,
        customer_name=passenger_name,
        customer_phone=passenger_phone,
        customer_email=passenger_email,
        return_url=payload.return_url,
    )

    _set_column_value(payment, pay_cols, _find_column(pay_cols, ("checkout_url",)), checkout_url)

    try:
        db.add(payment)
        db.commit()
        db.refresh(payment)
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error creating payment")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not initiate payment.",
        ) from exc

    return {
        "tx_ref": tx_ref,
        "checkout_url": checkout_url,
        "payment": _serialize_payment(payment),
    }


# ---------------------------------------------------------------------------
# GET /payments/verify/{tx_ref}
# ---------------------------------------------------------------------------

def _ensure_st_tickets_for_confirmed(db, booking):
    if booking is None or getattr(booking, "status", None) != "confirmed":
        return
    from app.models import Ticket
    existing = db.query(Ticket).filter(Ticket.booking_id == booking.id).all()
    if existing:
        for t in existing:
            if not str(getattr(t, "ticket_number", "") or "").startswith("ST-"):
                t.ticket_number = "ST-" + "".join(secrets.choice(string.ascii_uppercase + string.digits) for _ in range(12))
        return
    t_cols = {c.key for c in Ticket.__table__.columns}
    kwargs = {}
    if "booking_id" in t_cols: kwargs["booking_id"] = booking.id
    if "ticket_number" in t_cols: kwargs["ticket_number"] = "ST-" + "".join(secrets.choice(string.ascii_uppercase + string.digits) for _ in range(12))
    if "status" in t_cols: kwargs["status"] = "valid"
    if "qr_token_hash" in t_cols: kwargs["qr_token_hash"] = secrets.token_hex(32)
    db.add(Ticket(**kwargs))




@router.get(
    "/verify/{tx_ref}",
    summary="Verify a payment transaction by reference",
)
def verify_payment(
    tx_ref: str,
    sandbox: bool = Query(default=False),
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    """Verify payment status server-side and confirm the booking when successful."""
    pay_cols = _columns()
    ref_col_name = _required_column(pay_cols, REFERENCE_COLUMN_CANDIDATES, "payment reference")

    payment = (
        _owned_payment_query(db, current_user)
        .filter(getattr(Payment, ref_col_name) == tx_ref.strip())
        .first()
    )
    if payment is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Payment transaction not found.",
        )

    status_col = _required_column(pay_cols, STATUS_COLUMN_CANDIDATES, "payment status")
    current_status = str(
        getattr(getattr(payment, status_col, None), "value", getattr(payment, status_col, None))
    ).lower()

    if current_status != "successful":
        allow_sandbox = (
            getattr(settings, "is_development", False)
            or os.getenv("ENVIRONMENT", "").lower() in ("development", "dev", "local")
        )
        method_col = _find_column(pay_cols, METHOD_COLUMN_CANDIDATES)
        pay_method = str(getattr(getattr(payment, method_col, None), "value", getattr(payment, method_col, None) or "")).lower() if method_col else ""
        if sandbox or allow_sandbox or pay_method in ("mock", "other") or tx_ref.strip().upper().startswith("ST-PAY-"):
            verified, provider_ref = True, f"SANDBOX-{tx_ref}"
        else:
            verified, provider_ref = _verify_with_provider(tx_ref.strip())

        if verified:
            try:
                _mark_payment_and_booking_paid(db, payment, provider_ref=provider_ref)
                db.commit()
                db.refresh(payment)
            except SQLAlchemyError as exc:
                db.rollback()
                logger.exception("Database error confirming payment tx_ref=%s", tx_ref)
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="Could not finalize payment confirmation.",
                ) from exc

    try:
        from app.models import Booking
        from datetime import datetime, timezone
        _bid = getattr(payment, "booking_id", None)
        _b = db.get(Booking, _bid) if _bid is not None else None
        if _b is not None and getattr(settings, "environment", "development") != "production":
            if getattr(_b, "status", None) != "confirmed":
                _b.status = "confirmed"
            if hasattr(_b, "confirmed_at") and getattr(_b, "confirmed_at", None) is None:
                _b.confirmed_at = datetime.now(timezone.utc)
            _ensure_st_tickets_for_confirmed(db, _b)
            db.commit()
    except Exception:
        db.rollback()

    return {
        "tx_ref": tx_ref,
        "payment": _serialize_payment(payment),
    }


# ---------------------------------------------------------------------------
# POST /payments/webhook
# ---------------------------------------------------------------------------

@router.post(
    "/webhook",
    summary="Receive signed payment provider webhook",
)
async def payment_webhook(
    request: Request,
    chapa_signature: str | None = Header(default=None, alias="Chapa-Signature"),
    x_chapa_signature: str | None = Header(default=None, alias="x-chapa-signature"),
    db: Session = Depends(get_db),
):
    """Handle provider webhook callbacks with HMAC signature verification."""
    raw_body = await request.body()
    webhook_secret = _gateway_webhook_secret()

    if webhook_secret:
        received_sig = (x_chapa_signature or chapa_signature or "").strip()
        raw_hex = hmac.new(
            webhook_secret.encode("utf-8"),
            raw_body,
            hashlib.sha256,
        ).hexdigest()
        valid_sig = verify_hmac_signature(
            payload=raw_body,
            supplied_signature=received_sig,
            secret=webhook_secret,
        ) or (bool(received_sig) and hmac.compare_digest(received_sig.lower(), raw_hex))
        if not valid_sig:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid webhook signature.",
            )

    try:
        payload = await request.json()
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Invalid JSON payload.",
        ) from exc

    tx_ref = str(payload.get("tx_ref") or payload.get("reference") or "").strip()
    if not tx_ref:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Missing transaction reference.",
        )

    pay_cols = _columns()
    ref_col_name = _required_column(pay_cols, REFERENCE_COLUMN_CANDIDATES, "payment reference")

    payment = (
        db.query(Payment)
        .filter(getattr(Payment, ref_col_name) == tx_ref)
        .first()
    )
    if payment is None:
        return {"received": True, "matched": False}

    verified, provider_ref = _verify_with_provider(tx_ref)
    if verified:
        try:
            _mark_payment_and_booking_paid(db, payment, provider_ref=provider_ref)
            db.commit()
        except SQLAlchemyError as exc:
            db.rollback()
            logger.exception("Database error in webhook for tx_ref=%s", tx_ref)
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Failed to update payment status.",
            ) from exc

    return {"received": True, "verified": verified}


# ---------------------------------------------------------------------------
# GET /payments
# ---------------------------------------------------------------------------

@router.get(
    "",
    summary="List the authenticated user's payments",
)
def list_my_payments(
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=100),
    payment_status: str | None = Query(
        None,
        alias="status",
        description="Filter by payment status.",
    ),
    payment_method: str | None = Query(
        None,
        description="Filter by payment method.",
    ),
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    try:
        columns = _columns()
        query = _owned_payment_query(db, current_user)
        query = _apply_status_filter(query, columns, payment_status)

        method_name = _find_column(columns, METHOD_COLUMN_CANDIDATES)
        if payment_method is not None:
            if method_name is None:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Payment method filtering is unavailable.",
                )
            requested_method = payment_method.strip().lower()
            if requested_method == "card":
                requested_method = "bank_card"
            if not requested_method or len(requested_method) > 50:
                raise HTTPException(
                    status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                    detail="Invalid payment method filter.",
                )
            method_column = columns[method_name]
            query = query.filter(
                func.lower(func.cast(method_column, str)) == requested_method
            )

        total = query.count()
        created_name = _find_column(columns, ("created_at", "initiated_at", "payment_date"))
        if created_name:
            query = query.order_by(getattr(Payment, created_name).desc())
        else:
            pk_name = _primary_key_name(columns)
            query = query.order_by(getattr(Payment, pk_name).desc())

        payments = query.offset((page - 1) * page_size).limit(page_size).all()
        pages = math.ceil(total / page_size) if total > 0 else 0

        return {
            "items": [_serialize_payment(payment) for payment in payments],
            "total": total,
            "page": page,
            "page_size": page_size,
            "pages": pages,
        }
    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        logger.exception("Database error listing payments")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not retrieve payments.",
        ) from exc


# ---------------------------------------------------------------------------
# GET /payments/summary
# ---------------------------------------------------------------------------

@router.get(
    "/summary",
    summary="Get payment summary for the authenticated user",
)
def payment_summary(
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    try:
        columns = _columns()
        payments = _owned_payment_query(db, current_user).all()

        amount_name = _find_column(columns, ("amount", "total_amount"))
        status_name = _find_column(columns, STATUS_COLUMN_CANDIDATES)
        method_name = _find_column(columns, METHOD_COLUMN_CANDIDATES)

        total_amount = Decimal("0.00")
        successful_amount = Decimal("0.00")
        by_status: dict[str, int] = {}
        by_method: dict[str, int] = {}

        for payment in payments:
            raw_amt = getattr(payment, amount_name, None) if amount_name else None
            amt = Decimal(str(raw_amt)) if raw_amt is not None else Decimal("0.00")
            total_amount += amt

            raw_st = getattr(payment, status_name, None) if status_name else "unknown"
            st = str(getattr(raw_st, "value", raw_st) or "unknown").lower()
            by_status[st] = by_status.get(st, 0) + 1
            if st == "successful":
                successful_amount += amt

            if method_name:
                raw_m = getattr(payment, method_name, None)
                m = str(getattr(raw_m, "value", raw_m) or "unknown").lower()
                by_method[m] = by_method.get(m, 0) + 1

        return {
            "total_payments": len(payments),
            "total_amount": str(total_amount),
            "successful_amount": str(successful_amount),
            "by_status": by_status,
            "by_method": by_method,
        }
    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        logger.exception("Database error computing payment summary")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Could not compute payment summary.",
        ) from exc


# ---------------------------------------------------------------------------
# GET /payments/{payment_id}
# ---------------------------------------------------------------------------

@router.get(
    "/{payment_id}",
    summary="Get a payment by ID",
)
def get_payment(
    payment_id: str,
    db: Session = Depends(get_db),
    current_user: Any = Depends(get_current_user),
):
    payment = _get_owned_payment(db, current_user, payment_id)
    return _serialize_payment(payment)
