
"""
SmartTrip Ethiopia — Notification Integration
===============================================

Production-oriented asynchronous email notifications.

Supported notification types:
- Booking confirmation
- Payment confirmation
- Electronic ticket issuance
- Trip reminders
- General transactional notifications

Design:
- Standard-library email and SMTP implementation
- Asynchronous interface for FastAPI
- SMTP configuration through environment variables
- HTML escaping for user-provided values
- No logging of credentials or message contents
- Explicit configuration and delivery errors
- TLS encryption and configurable connection timeout

Important:
This module sends email directly. SMS, push notifications, durable
queues, retries, and delivery webhooks should be implemented as separate
integrations rather than falsely reporting delivery success.
"""

from __future__ import annotations

import asyncio
import logging
import os
import re
import smtplib
import ssl
from dataclasses import dataclass
from email.message import EmailMessage
from email.utils import formataddr
from html import escape
from typing import Final, Mapping


logger = logging.getLogger(__name__)

_EMAIL_PATTERN: Final[re.Pattern[str]] = re.compile(
    r"^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$"
)

_DEFAULT_TIMEOUT_SECONDS: Final[float] = 15.0
_MAX_SUBJECT_LENGTH: Final[int] = 200
_MAX_TEXT_BODY_LENGTH: Final[int] = 100_000


class NotificationError(Exception):
    """Base exception for notification-related failures."""


class NotificationConfigurationError(NotificationError):
    """Raised when notification configuration is missing or invalid."""


class NotificationDeliveryError(NotificationError):
    """Raised when the configured notification provider fails."""


class NotificationValidationError(NotificationError):
    """Raised when a notification contains invalid input."""


@dataclass(frozen=True, slots=True)
class SMTPSettings:
    """Validated SMTP connection settings."""

    host: str
    port: int
    username: str
    password: str
    sender_email: str
    sender_name: str = "SmartTrip Ethiopia"
    use_ssl: bool = False
    use_starttls: bool = True
    timeout_seconds: float = _DEFAULT_TIMEOUT_SECONDS

    @classmethod
    def from_environment(cls) -> SMTPSettings:
        """
        Load SMTP settings from environment variables.

        Required:
            SMTP_HOST
            SMTP_PORT
            SMTP_USERNAME
            SMTP_PASSWORD
            SMTP_FROM_EMAIL

        Optional:
            SMTP_FROM_NAME
            SMTP_USE_SSL
            SMTP_USE_STARTTLS
            SMTP_TIMEOUT_SECONDS

        SMTP_USE_SSL and SMTP_USE_STARTTLS must not both be enabled.
        """

        host = os.getenv("SMTP_HOST", "").strip()
        username = os.getenv("SMTP_USERNAME", "").strip()
        password = os.getenv("SMTP_PASSWORD", "")
        sender_email = os.getenv("SMTP_FROM_EMAIL", "").strip()
        sender_name = os.getenv(
            "SMTP_FROM_NAME", "SmartTrip Ethiopia"
        ).strip()

        port_value = os.getenv("SMTP_PORT", "").strip()
        ssl_value = os.getenv("SMTP_USE_SSL", "false").strip().lower()
        starttls_value = os.getenv(
            "SMTP_USE_STARTTLS", "true"
        ).strip().lower()
        timeout_value = os.getenv(
            "SMTP_TIMEOUT_SECONDS",
            str(_DEFAULT_TIMEOUT_SECONDS),
        ).strip()

        missing = [
            name
            for name, value in (
                ("SMTP_HOST", host),
                ("SMTP_PORT", port_value),
                ("SMTP_USERNAME", username),
                ("SMTP_PASSWORD", password),
                ("SMTP_FROM_EMAIL", sender_email),
            )
            if not value
        ]

        if missing:
            raise NotificationConfigurationError(
                "Missing required SMTP environment variables: "
                + ", ".join(missing)
            )

        try:
            port = int(port_value)
        except ValueError as exc:
            raise NotificationConfigurationError(
                "SMTP_PORT must be an integer."
            ) from exc

        if not 1 <= port <= 65535:
            raise NotificationConfigurationError(
                "SMTP_PORT must be between 1 and 65535."
            )

        if ssl_value not in {"true", "false", "1", "0", "yes", "no"}:
            raise NotificationConfigurationError(
                "SMTP_USE_SSL must be a boolean value."
            )

        if starttls_value not in {
            "true", "false", "1", "0", "yes", "no"
        }:
            raise NotificationConfigurationError(
                "SMTP_USE_STARTTLS must be a boolean value."
            )

        use_ssl = ssl_value in {"true", "1", "yes"}
        use_starttls = starttls_value in {"true", "1", "yes"}

        if use_ssl and use_starttls:
            raise NotificationConfigurationError(
                "Use either SMTP over SSL or STARTTLS, not both."
            )

        if not use_ssl and not use_starttls:
            raise NotificationConfigurationError(
                "SMTP must use SSL or STARTTLS to protect credentials."
            )

        try:
            timeout_seconds = float(timeout_value)
        except ValueError as exc:
            raise NotificationConfigurationError(
                "SMTP_TIMEOUT_SECONDS must be a number."
            ) from exc

        if not 1 <= timeout_seconds <= 120:
            raise NotificationConfigurationError(
                "SMTP_TIMEOUT_SECONDS must be between 1 and 120."
            )

        _validate_email(sender_email, "SMTP_FROM_EMAIL")

        if not host or any(char.isspace() for char in host):
            raise NotificationConfigurationError(
                "SMTP_HOST is invalid."
            )

        if not sender_name:
            sender_name = "SmartTrip Ethiopia"

        return cls(
            host=host,
            port=port,
            username=username,
            password=password,
            sender_email=sender_email,
            sender_name=sender_name,
            use_ssl=use_ssl,
            use_starttls=use_starttls,
            timeout_seconds=timeout_seconds,
        )


def _validate_email(email: str, field_name: str = "email") -> str:
    """Validate a basic email address and return its normalized form."""

    if not isinstance(email, str):
        raise NotificationValidationError(
            f"{field_name} must be a string."
        )

    normalized = email.strip()

    if len(normalized) > 254 or not _EMAIL_PATTERN.fullmatch(normalized):
        raise NotificationValidationError(
            f"{field_name} is not a valid email address."
        )

    return normalized


def _validate_text(
    value: str,
    field_name: str,
    *,
    max_length: int,
    allow_empty: bool = False,
) -> str:
    """Validate plain text used in email headers or bodies."""

    if not isinstance(value, str):
        raise NotificationValidationError(
            f"{field_name} must be a string."
        )

    normalized = value.strip()

    if not allow_empty and not normalized:
        raise NotificationValidationError(
            f"{field_name} cannot be empty."
        )

    if len(normalized) > max_length:
        raise NotificationValidationError(
            f"{field_name} exceeds the maximum length of "
            f"{max_length} characters."
        )

    return normalized


def _validate_url(url: str | None) -> str | None:
    """
    Accept only absolute HTTP(S) URLs for notification links.

    Do not place secret tokens or credentials in URLs.
    """

    if url is None:
        return None

    normalized = _validate_text(
        url,
        "action_url",
        max_length=2048,
    )

    if any(ord(char) < 32 for char in normalized):
        raise NotificationValidationError(
            "action_url contains invalid control characters."
        )

    if not normalized.startswith(("https://", "http://")):
        raise NotificationValidationError(
            "action_url must begin with https:// or http://."
        )

    from urllib.parse import urlsplit

    parsed = urlsplit(normalized)

    if not parsed.hostname or parsed.username or parsed.password:
        raise NotificationValidationError(
            "action_url must contain a valid host and no embedded credentials."
        )

    return normalized


@dataclass(frozen=True, slots=True)
class NotificationMessage:
    """Immutable email notification request."""

    recipient: str
    subject: str
    text_body: str
    html_body: str | None = None
    reply_to: str | None = None

    def validated(self) -> NotificationMessage:
        """Return a validated copy of this notification."""

        recipient = _validate_email(self.recipient, "recipient")

        subject = _validate_text(
            self.subject,
            "subject",
            max_length=_MAX_SUBJECT_LENGTH,
        )

        if "\r" in subject or "\n" in subject:
            raise NotificationValidationError(
                "Email subject cannot contain newline characters."
            )

        text_body = _validate_text(
            self.text_body,
            "text_body",
            max_length=_MAX_TEXT_BODY_LENGTH,
        )

        html_body = self.html_body

        if html_body is not None:
            html_body = _validate_text(
                html_body,
                "html_body",
                max_length=_MAX_TEXT_BODY_LENGTH,
            )

        reply_to = self.reply_to

        if reply_to is not None:
            reply_to = _validate_email(reply_to, "reply_to")

        return NotificationMessage(
            recipient=recipient,
            subject=subject,
            text_body=text_body,
            html_body=html_body,
            reply_to=reply_to,
        )


class EmailNotificationService:
    """
    SMTP-backed notification service.

    Create one instance through application dependency wiring and reuse it.
    Each send operation runs blocking SMTP work in a worker thread so it
    does not block FastAPI's asynchronous event loop.
    """

    def __init__(self, settings: SMTPSettings | None = None) -> None:
        self._settings = settings

    def _get_settings(self) -> SMTPSettings:
        """Load settings lazily, without reading secrets at module import."""

        if self._settings is None:
            self._settings = SMTPSettings.from_environment()

        return self._settings

    def _build_email(
        self,
        message: NotificationMessage,
        settings: SMTPSettings,
    ) -> EmailMessage:
        """Construct a standards-compliant email message."""

        validated = message.validated()

        email = EmailMessage()
        email["Subject"] = validated.subject
        email["From"] = formataddr(
            (settings.sender_name, settings.sender_email)
        )
        email["To"] = validated.recipient

        if validated.reply_to:
            email["Reply-To"] = validated.reply_to

        email.set_content(validated.text_body)

        if validated.html_body:
            email.add_alternative(
                validated.html_body,
                subtype="html",
            )

        return email

    def _send_sync(self, message: NotificationMessage) -> None:
        """Perform the blocking SMTP transaction."""

        settings = self._get_settings()
        email = self._build_email(message, settings)
        tls_context = ssl.create_default_context()

        try:
            if settings.use_ssl:
                with smtplib.SMTP_SSL(
                    settings.host,
                    settings.port,
                    timeout=settings.timeout_seconds,
                    context=tls_context,
                ) as server:
                    server.login(settings.username, settings.password)
                    server.send_message(email)
            else:
                with smtplib.SMTP(
                    settings.host,
                    settings.port,
                    timeout=settings.timeout_seconds,
                ) as server:
                    server.ehlo()
                    server.starttls(context=tls_context)
                    server.ehlo()
                    server.login(settings.username, settings.password)
                    server.send_message(email)

        except (smtplib.SMTPException, OSError, TimeoutError) as exc:
            # Do not log credentials, message bodies, or provider responses.
            logger.warning(
                "Email delivery failed; provider=%s",
                settings.host,
            )
            raise NotificationDeliveryError(
                "The email provider could not deliver the notification."
            ) from exc

        logger.info(
            "Email accepted by SMTP provider; provider=%s",
            settings.host,
        )

    async def send(self, message: NotificationMessage) -> None:
        """
        Send one email notification asynchronously.

        SMTP acceptance does not guarantee that the message reached the
        recipient's inbox. Delivery status requires provider tracking.
        """

        validated = message.validated()

        try:
            await asyncio.to_thread(self._send_sync, validated)
        except NotificationError:
            raise
        except Exception as exc:
            logger.exception("Unexpected notification service failure.")
            raise NotificationDeliveryError(
                "An unexpected notification error occurred."
            ) from exc

    async def send_booking_confirmation(
        self,
        *,
        recipient: str,
        passenger_name: str,
        booking_reference: str,
        origin: str,
        destination: str,
        departure_time: str,
        action_url: str | None = None,
    ) -> None:
        """Send a booking confirmation email."""

        passenger_name = _validate_text(
            passenger_name, "passenger_name", max_length=150
        )
        booking_reference = _validate_text(
            booking_reference, "booking_reference", max_length=100
        )
        origin = _validate_text(origin, "origin", max_length=150)
        destination = _validate_text(
            destination, "destination", max_length=150
        )
        departure_time = _validate_text(
            departure_time, "departure_time", max_length=100
        )
        action_url = _validate_url(action_url)

        text_body = (
            f"Hello {passenger_name},\n\n"
            "Your SmartTrip Ethiopia booking has been confirmed.\n\n"
            f"Booking reference: {booking_reference}\n"
            f"From: {origin}\n"
            f"To: {destination}\n"
            f"Departure: {departure_time}\n\n"
        )

        if action_url:
            text_body += f"View your booking: {action_url}\n\n"

        text_body += "Thank you for using SmartTrip Ethiopia."

        html_body = f"""
        <!doctype html>
        <html lang="en">
          <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>Booking confirmation</title>
          </head>
          <body style="font-family:Arial,sans-serif;line-height:1.6">
            <main>
              <h2>SmartTrip Ethiopia</h2>
              <h3>Booking confirmed</h3>
              <p>Hello {escape(passenger_name)},</p>
              <p>Your booking has been confirmed.</p>
              <p><strong>Booking reference:</strong>
                 {escape(booking_reference)}</p>
              <p><strong>From:</strong> {escape(origin)}</p>
              <p><strong>To:</strong> {escape(destination)}</p>
              <p><strong>Departure:</strong>
                 {escape(departure_time)}</p>
              {
                  f'<p><a href="{escape(action_url, quote=True)}">'
                  'View your booking</a></p>'
                  if action_url
                  else ''
              }
              <p>Thank you for using SmartTrip Ethiopia.</p>
            </main>
          </body>
        </html>
        """

        await self.send(
            NotificationMessage(
                recipient=recipient,
                subject=f"Booking confirmed — {booking_reference}",
                text_body=text_body,
                html_body=html_body,
            )
        )

    async def send_payment_confirmation(
        self,
        *,
        recipient: str,
        passenger_name: str,
        payment_reference: str,
        amount: str,
        currency: str = "ETB",
    ) -> None:
        """Send a payment confirmation email."""

        passenger_name = _validate_text(
            passenger_name, "passenger_name", max_length=150
        )
        payment_reference = _validate_text(
            payment_reference, "payment_reference", max_length=100
        )
        amount = _validate_text(amount, "amount", max_length=50)
        currency = _validate_text(currency, "currency", max_length=10)

        await self.send(
            NotificationMessage(
                recipient=recipient,
                subject=f"Payment confirmed — {payment_reference}",
                text_body=(
                    f"Hello {passenger_name},\n\n"
                    "Your payment has been confirmed.\n"
                    f"Payment reference: {payment_reference}\n"
                    f"Amount: {amount} {currency}\n\n"
                    "Thank you for using SmartTrip Ethiopia."
                ),
                html_body=(
                    "<!doctype html><html lang='en'><body>"
                    "<h2>SmartTrip Ethiopia</h2>"
                    "<h3>Payment confirmed</h3>"
                    f"<p>Hello {escape(passenger_name)},</p>"
                    "<p>Your payment has been confirmed.</p>"
                    f"<p><strong>Payment reference:</strong> "
                    f"{escape(payment_reference)}</p>"
                    f"<p><strong>Amount:</strong> {escape(amount)} "
                    f"{escape(currency)}</p>"
                    "</body></html>"
                ),
            )
        )

    async def send_ticket_issued(
        self,
        *,
        recipient: str,
        passenger_name: str,
        ticket_number: str,
        booking_reference: str,
    ) -> None:
        """Notify the passenger that an electronic ticket was issued."""

        passenger_name = _validate_text(
            passenger_name, "passenger_name", max_length=150
        )
        ticket_number = _validate_text(
            ticket_number, "ticket_number", max_length=100
        )
        booking_reference = _validate_text(
            booking_reference, "booking_reference", max_length=100
        )

        await self.send(
            NotificationMessage(
                recipient=recipient,
                subject=f"Electronic ticket issued — {ticket_number}",
                text_body=(
                    f"Hello {passenger_name},\n\n"
                    "Your SmartTrip Ethiopia electronic ticket is ready.\n"
                    f"Ticket number: {ticket_number}\n"
                    f"Booking reference: {booking_reference}\n\n"
                    "Keep your ticket available when boarding. "
                    "Present the ticket or its QR code when requested."
                ),
                html_body=(
                    "<!doctype html><html lang='en'><body>"
                    "<h2>SmartTrip Ethiopia</h2>"
                    "<h3>Your electronic ticket is ready</h3>"
                    f"<p>Hello {escape(passenger_name)},</p>"
                    f"<p><strong>Ticket number:</strong> "
                    f"{escape(ticket_number)}</p>"
                    f"<p><strong>Booking reference:</strong> "
                    f"{escape(booking_reference)}</p>"
                    "<p>Keep your ticket available when boarding.</p>"
                    "</body></html>"
                ),
            )
        )

    async def send_trip_reminder(
        self,
        *,
        recipient: str,
        passenger_name: str,
        booking_reference: str,
        departure_time: str,
        origin: str,
        destination: str,
    ) -> None:
        """Send a reminder for an upcoming trip."""

        passenger_name = _validate_text(
            passenger_name, "passenger_name", max_length=150
        )
        booking_reference = _validate_text(
            booking_reference, "booking_reference", max_length=100
        )
        departure_time = _validate_text(
            departure_time, "departure_time", max_length=100
        )
        origin = _validate_text(origin, "origin", max_length=150)
        destination = _validate_text(
            destination, "destination", max_length=150
        )

        await self.send(
            NotificationMessage(
                recipient=recipient,
                subject="Trip reminder — SmartTrip Ethiopia",
                text_body=(
                    f"Hello {passenger_name},\n\n"
                    "This is a reminder about your upcoming trip.\n"
                    f"Booking reference: {booking_reference}\n"
                    f"From: {origin}\n"
                    f"To: {destination}\n"
                    f"Departure: {departure_time}\n\n"
                    "Please arrive at the departure point in good time."
                ),
                html_body=(
                    "<!doctype html><html lang='en'><body>"
                    "<h2>SmartTrip Ethiopia</h2>"
                    "<h3>Upcoming trip reminder</h3>"
                    f"<p>Hello {escape(passenger_name)},</p>"
                    f"<p><strong>Booking reference:</strong> "
                    f"{escape(booking_reference)}</p>"
                    f"<p><strong>From:</strong> {escape(origin)}</p>"
                    f"<p><strong>To:</strong> {escape(destination)}</p>"
                    f"<p><strong>Departure:</strong> "
                    f"{escape(departure_time)}</p>"
                    "<p>Please arrive at the departure point in good time.</p>"
                    "</body></html>"
                ),
            )
        )


def build_notification_service() -> EmailNotificationService:
    """Factory for application dependency wiring."""

    return EmailNotificationService()


__all__ = [
    "EmailNotificationService",
    "NotificationConfigurationError",
    "NotificationDeliveryError",
    "NotificationError",
    "NotificationMessage",
    "NotificationValidationError",
    "SMTPSettings",
    "build_notification_service",
]
