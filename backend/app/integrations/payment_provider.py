"""
SmartTrip Ethiopia — Payment Provider Integration.

Provides a common interface for payment initiation and verification across
Ethiopian mobile wallets and bank channels (Telebirr, CBE Birr, Amole,
and Bank Transfer) for the SmartTrip mobile application and backend.

Security principles:
- Never trust a mobile-app payment-success message by itself.
- Verify payment status with the provider's trusted server-side API.
- Never store card PINs, banking passwords, or provider secrets here.
- Do not mark a booking as paid from an unverified callback.
- Real payment integrations require official provider documentation,
  merchant credentials, callback authentication, and provider-side testing.
"""

from __future__ import annotations

import hashlib
import hmac
import logging
import secrets
from dataclasses import dataclass
from decimal import Decimal, InvalidOperation
from enum import Enum
from typing import Any, Mapping, Protocol
from urllib.parse import urlparse

import httpx

from app.config import settings


logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# Exceptions
# ---------------------------------------------------------------------------

class PaymentProviderError(Exception):
    """Base exception for payment-provider failures."""


class PaymentProviderNotConfiguredError(PaymentProviderError):
    """Raised when a real provider has not been configured."""


class PaymentVerificationError(PaymentProviderError):
    """Raised when a payment cannot be securely verified."""


class InvalidProviderResponseError(PaymentProviderError):
    """Raised when a provider response is invalid or incomplete."""


# ---------------------------------------------------------------------------
# Supported provider identifiers
# ---------------------------------------------------------------------------

class PaymentProviderName(str, Enum):
    TELEBIRR = "telebirr"
    CBE_BIRR = "cbe_birr"
    AMOLE = "amole"
    BANK_TRANSFER = "bank_transfer"
    OTHER = "other"


class ProviderPaymentStatus(str, Enum):
    PENDING = "pending"
    PROCESSING = "processing"
    SUCCESSFUL = "successful"
    FAILED = "failed"
    CANCELLED = "cancelled"
    REFUNDED = "refunded"


# ---------------------------------------------------------------------------
# Data transfer objects
# ---------------------------------------------------------------------------

@dataclass(frozen=True, slots=True)
class PaymentInitiation:
    """Normalized response returned when a provider starts a payment."""

    provider: PaymentProviderName
    merchant_reference: str
    provider_transaction_id: str | None
    status: ProviderPaymentStatus
    checkout_url: str | None = None
    message: str | None = None


@dataclass(frozen=True, slots=True)
class VerifiedPayment:
    """Payment data independently verified with the provider."""

    provider: PaymentProviderName
    merchant_reference: str
    provider_transaction_id: str
    status: ProviderPaymentStatus
    amount: Decimal
    currency: str


@dataclass(frozen=True, slots=True)
class ProviderConfiguration:
    """Non-secret configuration for one payment provider."""

    name: PaymentProviderName
    enabled: bool
    api_base_url: str | None = None
    merchant_id: str | None = None
    timeout_seconds: float = 20.0


# ---------------------------------------------------------------------------
# Provider interface
# ---------------------------------------------------------------------------

class PaymentProvider(Protocol):
    """Contract implemented by each real payment-provider adapter."""

    @property
    def name(self) -> PaymentProviderName:
        ...

    async def initiate(
        self,
        *,
        merchant_reference: str,
        amount: Decimal,
        currency: str,
        customer_phone: str | None = None,
        return_url: str | None = None,
    ) -> PaymentInitiation:
        ...

    async def verify(
        self,
        *,
        merchant_reference: str,
        provider_transaction_id: str | None = None,
    ) -> VerifiedPayment:
        ...


# ---------------------------------------------------------------------------
# General validation helpers
# ---------------------------------------------------------------------------

def _normalize_reference(value: str) -> str:
    reference = value.strip()

    if not reference or len(reference) > 128:
        raise ValueError("Invalid merchant payment reference.")

    return reference


def _normalize_currency(value: str) -> str:
    currency = value.strip().upper()

    if len(currency) != 3 or not currency.isalpha():
        raise ValueError("Currency must be a three-letter ISO code.")

    return currency


def _normalize_amount(value: Decimal | int | str) -> Decimal:
    try:
        amount = Decimal(str(value))
    except (InvalidOperation, ValueError, TypeError) as exc:
        raise ValueError("Payment amount is invalid.") from exc

    if not amount.is_finite() or amount <= Decimal("0"):
        raise ValueError("Payment amount must be greater than zero.")

    if amount.as_tuple().exponent < -2:
        raise ValueError("Payment amount cannot have more than two decimals.")

    return amount.quantize(Decimal("0.01"))


def _validate_https_url(value: str | None, *, field_name: str) -> str | None:
    if value is None:
        return None

    cleaned = value.strip()
    if not cleaned:
        return None

    parsed = urlparse(cleaned)

    if parsed.scheme != "https" or not parsed.hostname:
        raise ValueError(f"{field_name} must be an HTTPS URL.")

    if parsed.username or parsed.password:
        raise ValueError(f"{field_name} must not contain embedded credentials.")

    return cleaned


def create_merchant_reference() -> str:
    """
    Create a unique, unpredictable merchant reference.

    Persist the returned reference on the Payment record before contacting
    the provider. Use the persisted reference for retries and verification.
    """
    return f"STP-{secrets.token_hex(16).upper()}"


# ---------------------------------------------------------------------------
# Provider configuration
# ---------------------------------------------------------------------------

def _setting_string(name: str) -> str | None:
    """Read an optional configuration value without exposing secrets."""
    value = getattr(settings, name.lower(), None)

    if value is None:
        value = getattr(settings, name, None)

    if value is None:
        return None

    if hasattr(value, "get_secret_value"):
        value = value.get_secret_value()

    normalized = str(value).strip()
    return normalized or None


def _setting_bool(name: str, *, default: bool) -> bool:
    value = _setting_string(name)

    if value is None:
        return default

    normalized = value.lower()

    if normalized in {"1", "true", "yes", "on"}:
        return True

    if normalized in {"0", "false", "no", "off"}:
        return False

    raise ValueError(f"Invalid Boolean configuration for {name}.")


def _setting_float(name: str, *, default: float) -> float:
    value = _setting_string(name)

    if value is None:
        return default

    try:
        return float(value)
    except ValueError as exc:
        raise ValueError(f"Invalid numeric configuration for {name}.") from exc


def get_supported_ethiopian_channels() -> list[str]:
    """Return normalized Ethiopian bank and mobile wallet codes from settings."""
    raw = _setting_string("ETH_BANKS_SUPPORTED") or ""
    items: list[str] = []
    for part in raw.split(","):
        code = part.strip().upper()
        if code and code not in items:
            items.append(code)
    return items


def get_provider_configuration(
    provider: PaymentProviderName | str,
) -> ProviderConfiguration:
    """
    Read configuration from app.config.settings.

    Falls back cleanly to shared gateway settings when channel-specific
    URLs or merchant IDs are not set separately.
    """
    try:
        provider_name = (
            provider
            if isinstance(provider, PaymentProviderName)
            else PaymentProviderName(str(provider).strip().lower())
        )
    except ValueError as exc:
        raise ValueError("Unsupported payment provider.") from exc

    prefix = provider_name.value.upper()

    default_enabled = _setting_bool("PAYMENT_GATEWAY_ENABLED", default=False)
    enabled = _setting_bool(f"{prefix}_ENABLED", default=default_enabled)

    base_url = (
        _setting_string(f"{prefix}_API_BASE_URL")
        or _setting_string("PAYMENT_GATEWAY_API_BASE_URL")
    )
    merchant_id = (
        _setting_string(f"{prefix}_MERCHANT_ID")
        or _setting_string("PAYMENT_GATEWAY_PUBLIC_KEY")
    )
    default_timeout = _setting_float(
        "PAYMENT_GATEWAY_TIMEOUT_SECONDS",
        default=_setting_float("PAYMENT_DEFAULT_TIMEOUT_SECONDS", default=20.0),
    )
    timeout = _setting_float(f"{prefix}_TIMEOUT_SECONDS", default=default_timeout)

    if timeout <= 0 or timeout > 60:
        raise ValueError("Provider timeout must be between 0 and 60 seconds.")

    if base_url:
        _validate_https_url(base_url, field_name=f"{prefix}_API_BASE_URL")

    return ProviderConfiguration(
        name=provider_name,
        enabled=enabled,
        api_base_url=base_url,
        merchant_id=merchant_id,
        timeout_seconds=timeout,
    )


# ---------------------------------------------------------------------------
# Ethiopian Banks & Mobile Wallet Adapter (Gateway Checkout + Verification)
# ---------------------------------------------------------------------------

class EthiopianGatewayPaymentProvider:
    """
    Adapter for initiating and verifying payments across Ethiopian mobile
    wallets and bank channels (Telebirr, CBE Birr, Amole, and Ethiopian banks).
    """

    def __init__(self, provider: PaymentProviderName) -> None:
        self._name = provider
        self.configuration = get_provider_configuration(provider)

    @property
    def name(self) -> PaymentProviderName:
        return self._name

    def _secret_key(self) -> str:
        secret = _setting_string("PAYMENT_GATEWAY_SECRET_KEY")
        if not secret or secret.startswith("your_"):
            raise PaymentProviderNotConfiguredError(
                "PAYMENT_GATEWAY_SECRET_KEY is not configured in backend/.env."
            )
        return secret

    def _require_ready(self) -> tuple[str, str]:
        if not _setting_bool("PAYMENT_GATEWAY_ENABLED", default=False):
            raise PaymentProviderNotConfiguredError(
                "Payment gateway is disabled in configuration."
            )

        if not self.configuration.enabled:
            raise PaymentProviderNotConfiguredError(
                f"{self.name.value} payments are not enabled."
            )

        base_url = self.configuration.api_base_url
        if not base_url:
            raise PaymentProviderNotConfiguredError(
                f"{self.name.value} API URL is not configured."
            )

        secret_key = self._secret_key()
        return base_url.rstrip("/"), secret_key

    def _channel_payment_options(self) -> list[str] | None:
        """Return payment option hints tailored to the selected channel."""
        if self._name == PaymentProviderName.TELEBIRR:
            return ["telebirr"]
        if self._name == PaymentProviderName.CBE_BIRR:
            return ["cbe_birr"]
        if self._name == PaymentProviderName.AMOLE:
            return ["amole"]
        if self._name == PaymentProviderName.BANK_TRANSFER:
            if not _setting_bool("ETH_BANKS_ENABLED", default=True):
                return None
            channels = [c.lower() for c in get_supported_ethiopian_channels()]
            default_bank = (_setting_string("BANK_TRANSFER_DEFAULT_BANK") or "").strip().lower()
            if default_bank and default_bank in channels:
                channels.remove(default_bank)
                channels.insert(0, default_bank)
            return channels or None
        return None

    async def initiate(
        self,
        *,
        merchant_reference: str,
        amount: Decimal,
        currency: str,
        customer_phone: str | None = None,
        return_url: str | None = None,
    ) -> PaymentInitiation:
        reference = _normalize_reference(merchant_reference)
        normalized_amount = _normalize_amount(amount)
        normalized_currency = _normalize_currency(
            currency or (_setting_string("PAYMENT_CURRENCY") or "ETB")
        )

        base_url, secret_key = self._require_ready()

        effective_return_url = _validate_https_url(
            return_url or _setting_string("PAYMENT_RETURN_URL"),
            field_name="PAYMENT_RETURN_URL",
        )
        callback_url = _validate_https_url(
            _setting_string("PAYMENT_CALLBACK_URL"),
            field_name="PAYMENT_CALLBACK_URL",
        )

        payload: dict[str, Any] = {
            "amount": f"{normalized_amount:.2f}",
            "currency": normalized_currency,
            "tx_ref": reference,
            "first_name": "SmartTrip",
            "last_name": "Passenger",
            "customization": {
                "title": "SmartTrip",
                "description": f"SmartTrip ticket payment ({self._name.value})",
            },
        }

        if customer_phone and customer_phone.strip():
            payload["phone_number"] = customer_phone.strip()

        if effective_return_url:
            payload["return_url"] = effective_return_url

        if callback_url:
            payload["callback_url"] = callback_url

        payment_options = self._channel_payment_options()
        if payment_options:
            payload["payment_options"] = payment_options

        headers = {
            "Authorization": f"Bearer {secret_key}",
            "Content-Type": "application/json",
            "Accept": "application/json",
        }

        endpoint = f"{base_url}/transaction/initialize"

        try:
            async with httpx.AsyncClient(
                timeout=self.configuration.timeout_seconds
            ) as client:
                response = await client.post(endpoint, json=payload, headers=headers)
        except httpx.HTTPError as exc:
            logger.warning(
                "Payment initiation network error for provider=%s ref=%s",
                self._name.value,
                reference,
            )
            raise PaymentProviderError(
                "Unable to reach payment gateway to start checkout."
            ) from exc

        if response.status_code >= 400:
            logger.warning(
                "Payment initiation rejected status=%s provider=%s ref=%s",
                response.status_code,
                self._name.value,
                reference,
            )
            raise PaymentProviderError(
                f"Payment gateway rejected initiation (HTTP {response.status_code})."
            )

        try:
            body = response.json()
        except ValueError as exc:
            raise InvalidProviderResponseError(
                "Invalid JSON response from payment gateway."
            ) from exc

        data = body.get("data") if isinstance(body, Mapping) else None
        checkout_url = (
            str(data.get("checkout_url")).strip()
            if isinstance(data, Mapping) and data.get("checkout_url")
            else None
        )
        provider_tx_id = (
            str(data.get("id") or data.get("tx_ref") or reference).strip()
            if isinstance(data, Mapping)
            else reference
        )

        if not checkout_url:
            raise InvalidProviderResponseError(
                "Payment gateway did not return a checkout URL."
            )

        _validate_https_url(checkout_url, field_name="checkout_url")

        return PaymentInitiation(
            provider=self._name,
            merchant_reference=reference,
            provider_transaction_id=provider_tx_id,
            status=ProviderPaymentStatus.PENDING,
            checkout_url=checkout_url,
            message="Checkout initialized.",
        )

    async def verify(
        self,
        *,
        merchant_reference: str,
        provider_transaction_id: str | None = None,
    ) -> VerifiedPayment:
        reference = _normalize_reference(merchant_reference)
        base_url, secret_key = self._require_ready()

        headers = {
            "Authorization": f"Bearer {secret_key}",
            "Accept": "application/json",
        }

        verify_ref = (
            provider_transaction_id.strip()
            if provider_transaction_id and provider_transaction_id.strip()
            else reference
        )
        endpoint = f"{base_url}/transaction/verify/{verify_ref}"

        try:
            async with httpx.AsyncClient(
                timeout=self.configuration.timeout_seconds
            ) as client:
                response = await client.get(endpoint, headers=headers)
        except httpx.HTTPError as exc:
            logger.warning(
                "Payment verification network error for provider=%s ref=%s",
                self._name.value,
                reference,
            )
            raise PaymentVerificationError(
                "Unable to contact payment gateway to verify transaction."
            ) from exc

        if response.status_code >= 400:
            raise PaymentVerificationError(
                f"Payment verification failed (HTTP {response.status_code})."
            )

        try:
            body = response.json()
        except ValueError as exc:
            raise InvalidProviderResponseError(
                "Invalid JSON response during payment verification."
            ) from exc

        data = body.get("data") if isinstance(body, Mapping) else None
        if not isinstance(data, Mapping):
            raise InvalidProviderResponseError(
                "Missing transaction data in verification response."
            )

        raw_status = str(data.get("status") or "").strip().lower()
        if raw_status in {"success", "successful", "paid", "completed"}:
            normalized_status = ProviderPaymentStatus.SUCCESSFUL
        elif raw_status in {"pending", "initiated"}:
            normalized_status = ProviderPaymentStatus.PENDING
        elif raw_status in {"processing"}:
            normalized_status = ProviderPaymentStatus.PROCESSING
        elif raw_status in {"cancelled", "canceled"}:
            normalized_status = ProviderPaymentStatus.CANCELLED
        elif raw_status in {"refunded"}:
            normalized_status = ProviderPaymentStatus.REFUNDED
        else:
            normalized_status = ProviderPaymentStatus.FAILED

        provider_tx_id = str(
            data.get("reference")
            or data.get("id")
            or provider_transaction_id
            or reference
        ).strip()

        normalized_payload = {
            "merchant_reference": str(data.get("tx_ref") or reference),
            "provider_transaction_id": provider_tx_id,
            "status": normalized_status.value,
            "amount": data.get("amount"),
            "currency": data.get("currency")
            or (_setting_string("PAYMENT_CURRENCY") or "ETB"),
        }

        return parse_verified_payment(
            provider=self._name,
            response=normalized_payload,
        )


# ---------------------------------------------------------------------------
# Provider registry
# ---------------------------------------------------------------------------

def get_payment_provider(
    provider: PaymentProviderName | str,
) -> PaymentProvider:
    """
    Return the configured adapter for a supported payment method.
    """
    try:
        provider_name = (
            provider
            if isinstance(provider, PaymentProviderName)
            else PaymentProviderName(str(provider).strip().lower())
        )
    except ValueError as exc:
        raise ValueError("Unsupported payment provider.") from exc

    if provider_name == PaymentProviderName.OTHER:
        raise PaymentProviderNotConfiguredError(
            "The 'other' payment method has no provider adapter."
        )

    return EthiopianGatewayPaymentProvider(provider_name)


# ---------------------------------------------------------------------------
# Callback verification helpers
# ---------------------------------------------------------------------------

def verify_hmac_signature(
    *,
    payload: bytes,
    supplied_signature: str,
    secret: str,
) -> bool:
    """
    Compare an HMAC-SHA256 signature securely.

    Use only if the provider's official documentation specifies HMAC-SHA256
    over exactly these payload bytes. Many providers use different signature
    formats; this generic helper is not a substitute for their requirements.
    """
    if not payload or not supplied_signature or not secret:
        return False

    expected = hmac.new(
        secret.encode("utf-8"),
        payload,
        hashlib.sha256,
    ).hexdigest()

    normalized = supplied_signature.strip().lower()

    # Accept an optional conventional "sha256=" prefix.
    if normalized.startswith("sha256="):
        normalized = normalized.removeprefix("sha256=")

    return hmac.compare_digest(expected, normalized)


def parse_verified_payment(
    *,
    provider: PaymentProviderName,
    response: Mapping[str, Any],
) -> VerifiedPayment:
    """
    Normalize a response only after its authenticity has been verified.

    This function validates field formats; it does not make an untrusted
    HTTP response trustworthy. The caller must authenticate the provider
    response and ensure its status represents a completed payment.
    """
    try:
        reference = _normalize_reference(str(response["merchant_reference"]))
        transaction_id = str(response["provider_transaction_id"]).strip()
        payment_status = ProviderPaymentStatus(
            str(response["status"]).strip().lower()
        )
        amount = _normalize_amount(response["amount"])
        currency = _normalize_currency(str(response["currency"]))
    except (KeyError, TypeError, ValueError, InvalidOperation) as exc:
        raise InvalidProviderResponseError(
            "The provider returned incomplete or invalid payment data."
        ) from exc

    if not transaction_id or len(transaction_id) > 128:
        raise InvalidProviderResponseError(
            "The provider transaction ID is invalid."
        )

    if payment_status != ProviderPaymentStatus.SUCCESSFUL:
        raise PaymentVerificationError(
            "The provider has not confirmed a successful payment."
        )

    return VerifiedPayment(
        provider=provider,
        merchant_reference=reference,
        provider_transaction_id=transaction_id,
        status=payment_status,
        amount=amount,
        currency=currency,
    )