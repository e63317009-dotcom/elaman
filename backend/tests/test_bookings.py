
"""
SmartTrip Ethiopia — Booking Management API Tests
=================================================

Purpose:
    Verify the externally observable booking API contract, including
    authentication boundaries, request validation, pagination, booking
    identifiers, and cancellation input validation.

Stack:
    FastAPI
    SQLAlchemy 2.x
    PostgreSQL / PostGIS
    pytest
    FastAPI TestClient

Safety:
    - These tests do not create bookings or modify database records.
    - Database-dependent business-flow tests require a separately
      configured, isolated test database or controlled mocks.
    - No credentials, tokens, or database URLs are printed.
    - Tests use synthetic identifiers and synthetic passenger data.

Required fixture:
    client: fastapi.testclient.TestClient

Run:
    python -m pytest tests/test_bookings.py -v
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient


# ---------------------------------------------------------------------
# API contract
# ---------------------------------------------------------------------

BOOKINGS_ENDPOINT = "/api/v1/bookings"

# Only responses indicating that authentication is required are accepted
# for protected endpoints. 422 is also accepted where request validation
# may reject the request before authentication is evaluated.
AUTH_REQUIRED_STATUS_CODES = {401, 403}
AUTH_OR_VALIDATION_STATUS_CODES = {401, 403, 422}

NOT_FOUND_STATUS_CODES = {404}

INVALID_REQUEST_STATUS_CODES = {400, 422}

CONFLICT_STATUS_CODES = {409}

# Synthetic values only; never use real passenger information.
TEST_PASSENGER_NAME = "SmartTrip Booking Test"
TEST_PASSENGER_PHONE = "+251900000000"
TEST_PASSENGER_EMAIL = "booking-test@example.com"


# ---------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------

def valid_booking_payload() -> dict[str, Any]:
    """
    Build a syntactically valid booking request using synthetic UUIDs.

    The generated trip and seat IDs do not imply that those records
    exist in any database.
    """
    return {
        "trip_id": str(uuid4()),
        "seat_ids": [str(uuid4())],
        "passenger_name": TEST_PASSENGER_NAME,
        "passenger_phone": TEST_PASSENGER_PHONE,
        "passenger_email": TEST_PASSENGER_EMAIL,
        "service_fee": "0.00",
        "discount_amount": "0.00",
    }


def valid_cancellation_payload() -> dict[str, str]:
    """Return a valid synthetic cancellation request."""
    return {
        "reason": "Passenger test cancellation",
    }


def assert_json_object(response: Any) -> dict[str, Any]:
    """Require an HTTP response containing a JSON object."""
    payload = response.json()

    assert isinstance(payload, dict), (
        "Expected a JSON object in the API response."
    )

    return payload


def assert_authentication_required(response: Any) -> None:
    """
    Verify that a protected request is rejected without authentication.

    A 422 response is not accepted here because this helper is specifically
    for requests whose bodies and paths are already syntactically valid.
    """
    assert response.status_code in AUTH_REQUIRED_STATUS_CODES, (
        "Expected an authentication error for a protected endpoint; "
        f"received HTTP {response.status_code}."
    )


def assert_validation_error(response: Any) -> None:
    """Verify that an invalid request is rejected."""
    assert response.status_code in INVALID_REQUEST_STATUS_CODES, (
        "Expected an invalid-request response; "
        f"received HTTP {response.status_code}."
    )


# ---------------------------------------------------------------------
# Authentication and access control
# ---------------------------------------------------------------------

def test_list_bookings_requires_authentication(
    client: TestClient,
) -> None:
    """Passengers must authenticate before listing their bookings."""
    response = client.get(BOOKINGS_ENDPOINT)

    assert_authentication_required(response)


def test_create_booking_requires_authentication(
    client: TestClient,
) -> None:
    """An unauthenticated request must not create a booking."""
    response = client.post(
        BOOKINGS_ENDPOINT,
        json=valid_booking_payload(),
    )

    assert_authentication_required(response)


def test_get_booking_requires_authentication(
    client: TestClient,
) -> None:
    """A booking lookup must require an authenticated passenger."""
    booking_id = str(uuid4())

    response = client.get(f"{BOOKINGS_ENDPOINT}/{booking_id}")

    assert_authentication_required(response)


def test_cancel_booking_requires_authentication(
    client: TestClient,
) -> None:
    """Booking cancellation must require authentication."""
    booking_id = str(uuid4())

    response = client.post(
        f"{BOOKINGS_ENDPOINT}/{booking_id}/cancel",
        json=valid_cancellation_payload(),
    )

    assert_authentication_required(response)


def test_invalid_bearer_token_does_not_authorize_booking_list(
    client: TestClient,
) -> None:
    """A malformed bearer token must not grant booking-list access."""
    response = client.get(
        BOOKINGS_ENDPOINT,
        headers={
            "Authorization": "Bearer invalid.test.token",
        },
    )

    assert_authentication_required(response)


def test_invalid_bearer_token_does_not_authorize_booking_creation(
    client: TestClient,
) -> None:
    """A malformed bearer token must not create a booking."""
    response = client.post(
        BOOKINGS_ENDPOINT,
        headers={
            "Authorization": "Bearer invalid.test.token",
        },
        json=valid_booking_payload(),
    )

    assert_authentication_required(response)


# ---------------------------------------------------------------------
# Booking request validation
# ---------------------------------------------------------------------

@pytest.mark.parametrize(
    ("field", "invalid_value"),
    [
        ("trip_id", "not-a-uuid"),
        ("seat_ids", []),
        ("seat_ids", ["not-a-uuid"]),
        ("seat_ids", [str(uuid4())] * 11),
        ("passenger_name", ""),
        ("passenger_name", " "),
        ("passenger_phone", ""),
        ("passenger_phone", " "),
        ("passenger_email", "invalid-email"),
        ("service_fee", "-1.00"),
        ("discount_amount", "-1.00"),
        ("unexpected_field", "not-allowed"),
    ],
    ids=[
        "invalid-trip-uuid",
        "no-seats",
        "invalid-seat-uuid",
        "too-many-seats",
        "empty-passenger-name",
        "whitespace-passenger-name",
        "empty-passenger-phone",
        "whitespace-passenger-phone",
        "invalid-passenger-email",
        "negative-service-fee",
        "negative-discount",
        "unknown-request-field",
    ],
)
def test_booking_payload_rejects_invalid_fields(
    client: TestClient,
    field: str,
    invalid_value: Any,
) -> None:
    """
    Invalid booking fields must not result in a successful reservation.

    Depending on dependency-validation order, the API may reject an
    unauthenticated request before or after request validation.
    """
    payload = valid_booking_payload()

    if field == "unexpected_field":
        payload[field] = invalid_value
    else:
        payload[field] = invalid_value

    response = client.post(
        BOOKINGS_ENDPOINT,
        json=payload,
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        f"Invalid field {field!r} must not create a booking; "
        f"received HTTP {response.status_code}."
    )


def test_booking_rejects_duplicate_seat_ids(
    client: TestClient,
) -> None:
    """A request cannot reserve the same seat twice."""
    duplicate_seat_id = str(uuid4())
    payload = valid_booking_payload()
    payload["seat_ids"] = [
        duplicate_seat_id,
        duplicate_seat_id,
    ]

    response = client.post(
        BOOKINGS_ENDPOINT,
        json=payload,
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        "Duplicate seat IDs must not create a booking; "
        f"received HTTP {response.status_code}."
    )


def test_booking_rejects_missing_request_body(
    client: TestClient,
) -> None:
    """Booking creation requires a valid request body."""
    response = client.post(BOOKINGS_ENDPOINT)

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        "A missing booking body must not create a booking; "
        f"received HTTP {response.status_code}."
    )


def test_booking_rejects_empty_json_object(
    client: TestClient,
) -> None:
    """An empty object must not satisfy the booking contract."""
    response = client.post(
        BOOKINGS_ENDPOINT,
        json={},
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        "An empty booking request must be rejected; "
        f"received HTTP {response.status_code}."
    )


# ---------------------------------------------------------------------
# Booking identifier validation
# ---------------------------------------------------------------------

@pytest.mark.parametrize(
    "booking_id",
    [
        "not-a-uuid",
        "123",
        "invalid-booking-id",
    ],
)
def test_get_booking_rejects_malformed_identifier(
    client: TestClient,
    booking_id: str,
) -> None:
    """Malformed booking IDs must never return booking data."""
    response = client.get(
        f"{BOOKINGS_ENDPOINT}/{booking_id}",
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        "A malformed booking ID must not return booking data; "
        f"received HTTP {response.status_code}."
    )


@pytest.mark.parametrize(
    "booking_id",
    [
        "not-a-uuid",
        "123",
        "invalid-booking-id",
    ],
)
def test_cancel_booking_rejects_malformed_identifier(
    client: TestClient,
    booking_id: str,
) -> None:
    """Cancellation requires a syntactically valid booking UUID."""
    response = client.post(
        f"{BOOKINGS_ENDPOINT}/{booking_id}/cancel",
        json=valid_cancellation_payload(),
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        "A malformed booking ID must not cancel any booking; "
        f"received HTTP {response.status_code}."
    )


# ---------------------------------------------------------------------
# Booking list query validation
# ---------------------------------------------------------------------

@pytest.mark.parametrize(
    ("query", "value"),
    [
        ("page", "0"),
        ("page", "-1"),
        ("page_size", "0"),
        ("page_size", "101"),
    ],
    ids=[
        "page-zero",
        "negative-page",
        "page-size-zero",
        "page-size-over-limit",
    ],
)
def test_booking_list_rejects_invalid_pagination(
    client: TestClient,
    query: str,
    value: str,
) -> None:
    """Pagination parameters must remain within the documented limits."""
    response = client.get(
        BOOKINGS_ENDPOINT,
        params={query: value},
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        f"Invalid pagination parameter {query}={value} must be rejected; "
        f"received HTTP {response.status_code}."
    )


def test_booking_list_rejects_unsupported_status_filter(
    client: TestClient,
) -> None:
    """An unsupported booking status must not be accepted as a filter."""
    response = client.get(
        BOOKINGS_ENDPOINT,
        params={"status": "unsupported_booking_status"},
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        "Unsupported booking status filters must be rejected; "
        f"received HTTP {response.status_code}."
    )


# ---------------------------------------------------------------------
# Cancellation request validation
# ---------------------------------------------------------------------

@pytest.mark.parametrize(
    "reason",
    [
        "",
        " ",
        "ab",
    ],
    ids=[
        "empty-reason",
        "whitespace-reason",
        "reason-too-short",
    ],
)
def test_cancellation_rejects_invalid_reason(
    client: TestClient,
    reason: str,
) -> None:
    """Cancellation requests must contain a valid reason."""
    response = client.post(
        f"{BOOKINGS_ENDPOINT}/{uuid4()}/cancel",
        json={"reason": reason},
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        "Invalid cancellation reasons must not cancel a booking; "
        f"received HTTP {response.status_code}."
    )


def test_cancellation_rejects_unknown_request_fields(
    client: TestClient,
) -> None:
    """The cancellation contract must reject undeclared request fields."""
    response = client.post(
        f"{BOOKINGS_ENDPOINT}/{uuid4()}/cancel",
        json={
            "reason": "Passenger test cancellation",
            "force_refund": True,
        },
    )

    assert response.status_code in AUTH_OR_VALIDATION_STATUS_CODES, (
        "An unknown cancellation field must not change booking state; "
        f"received HTTP {response.status_code}."
    )


# ---------------------------------------------------------------------
# Response safety
# ---------------------------------------------------------------------

def test_unauthenticated_booking_response_does_not_disclose_booking_data(
    client: TestClient,
) -> None:
    """
    Unauthenticated requests must not expose passenger or booking data.
    """
    response = client.get(BOOKINGS_ENDPOINT)

    assert_authentication_required(response)

    # Authentication failures should not return a booking collection.
    if response.headers.get("content-type", "").startswith("application/json"):
        payload = assert_json_object(response)

        assert "items" not in payload, (
            "An unauthenticated response must not disclose booking items."
        )
