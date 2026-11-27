
"""
SmartTrip Ethiopia — Authentication API Tests
================================================

Purpose:
    Verify authentication API behavior, including registration,
    login, duplicate-account prevention, invalid credentials,
    protected resources, and credential confidentiality.

Testing principles:
    - Use the isolated test database configured by conftest.py.
    - Never connect these tests to the production database.
    - Generate unique email addresses to avoid test collisions.
    - Never print or log passwords, tokens, or other credentials.
    - Keep assertions focused on externally observable API behavior.

Expected test fixture:
    client: fastapi.testclient.TestClient

Expected API contract (adapt to your existing implementation):
    POST /api/v1/auth/register
    POST /api/v1/auth/login
    GET  /api/v1/auth/me

Registration JSON:
    {
        "full_name": "SmartTrip Test User",
        "email": "user@example.com",
        "password": "A-Strong-Test-Password-2026!"
    }

Login JSON:
    {
        "email": "user@example.com",
        "password": "A-Strong-Test-Password-2026!"
    }

IMPORTANT:
    Route paths and request field names must match your actual backend.
"""

from __future__ import annotations

from collections.abc import Mapping
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient


# ---------------------------------------------------------------------------
# API contract
# Update these constants if your existing router uses different paths.
# ---------------------------------------------------------------------------

AUTH_PREFIX = "/api/v1/auth"

REGISTER_ENDPOINT = f"{AUTH_PREFIX}/register"
LOGIN_ENDPOINT = f"{AUTH_PREFIX}/login"
CURRENT_USER_ENDPOINT = f"{AUTH_PREFIX}/me"

SUCCESS_STATUS_CODES = {200, 201}

# Dedicated synthetic credentials for tests only.
TEST_PASSWORD = "A-Strong-Test-Password-2026!"


# ---------------------------------------------------------------------------
# Reusable test-data helpers
# ---------------------------------------------------------------------------

def make_test_user() -> dict[str, str]:
    """
    Return a unique synthetic user payload.

    A unique email reduces collisions when tests are run repeatedly
    or concurrently against an appropriately isolated test database.
    """
    unique_id = uuid4().hex

    return {
        "full_name": f"SmartTrip Test User {unique_id[:8]}",
        "email": f"smarttrip-{unique_id}@example.com",
        "password": TEST_PASSWORD,
    }


def response_json(response: object) -> dict:
    """
    Safely obtain a JSON object from an HTTP response.

    Fail with a useful assertion when the API returns an unexpected
    response format.
    """
    data = response.json()

    assert isinstance(data, dict), (
        "Expected the API response to contain a JSON object."
    )

    return data


def extract_access_token(payload: Mapping) -> str | None:
    """
    Extract a conventional access token without logging its value.

    Supports common token response shapes:
        {"access_token": "..."}
        {"token": "..."}
        {"data": {"access_token": "..."}}
    """
    candidates = [payload]

    nested_data = payload.get("data")
    if isinstance(nested_data, Mapping):
        candidates.append(nested_data)

    for candidate in candidates:
        for key in ("access_token", "token"):
            value = candidate.get(key)

            if isinstance(value, str) and value.strip():
                return value

    return None


def assert_no_password_disclosure(
    payload: Mapping,
    submitted_password: str,
) -> None:
    """
    Verify that API response fields do not disclose the submitted
    plaintext password or common password-hash fields.
    """
    forbidden_keys = {
        "password",
        "password_hash",
        "hashed_password",
        "hashedpassword",
    }

    def inspect(value: object) -> None:
        if isinstance(value, Mapping):
            for key, nested_value in value.items():
                assert str(key).lower() not in forbidden_keys, (
                    f"Authentication response disclosed a sensitive "
                    f"password-related field: {key!s}"
                )
                inspect(nested_value)

        elif isinstance(value, list):
            for item in value:
                inspect(item)

        elif isinstance(value, str):
            assert value != submitted_password, (
                "Authentication response disclosed the plaintext password."
            )

    inspect(payload)


# ---------------------------------------------------------------------------
# Registration tests
# ---------------------------------------------------------------------------

def test_register_new_user_returns_successful_response(
    client: TestClient,
) -> None:
    """A valid new user can create an account."""
    user = make_test_user()

    response = client.post(REGISTER_ENDPOINT, json=user)

    assert response.status_code in SUCCESS_STATUS_CODES, (
        "Valid registration should return HTTP 200 or 201; "
        f"received HTTP {response.status_code}."
    )

    payload = response_json(response)

    assert_no_password_disclosure(payload, user["password"])


def test_register_duplicate_email_is_rejected(
    client: TestClient,
) -> None:
    """The same email cannot create multiple accounts."""
    user = make_test_user()

    first_response = client.post(REGISTER_ENDPOINT, json=user)

    assert first_response.status_code in SUCCESS_STATUS_CODES, (
        "The initial registration must succeed before testing duplicates."
    )

    duplicate_response = client.post(REGISTER_ENDPOINT, json=user)

    assert duplicate_response.status_code in {400, 409, 422}, (
        "Duplicate registration should be rejected; "
        f"received HTTP {duplicate_response.status_code}."
    )


@pytest.mark.parametrize(
    "overrides",
    [
        {"email": ""},
        {"email": "not-an-email"},
        {"password": ""},
        {"full_name": ""},
    ],
    ids=[
        "empty-email",
        "malformed-email",
        "empty-password",
        "empty-full-name",
    ],
)
def test_register_rejects_invalid_required_fields(
    client: TestClient,
    overrides: dict[str, str],
) -> None:
    """Invalid required registration fields must not create an account."""
    user = make_test_user()
    user.update(overrides)

    response = client.post(REGISTER_ENDPOINT, json=user)

    assert response.status_code in {400, 422}, (
        "Invalid registration input should be rejected; "
        f"received HTTP {response.status_code}."
    )


def test_register_rejects_missing_request_body(
    client: TestClient,
) -> None:
    """Registration requires a valid request body."""
    response = client.post(REGISTER_ENDPOINT)

    assert response.status_code in {400, 415, 422}, (
        "A missing registration body should be rejected; "
        f"received HTTP {response.status_code}."
    )


# ---------------------------------------------------------------------------
# Login tests
# ---------------------------------------------------------------------------

def test_login_with_valid_credentials(
    client: TestClient,
) -> None:
    """A registered user can authenticate successfully."""
    user = make_test_user()

    registration = client.post(REGISTER_ENDPOINT, json=user)

    assert registration.status_code in SUCCESS_STATUS_CODES, (
        "User setup failed; valid-login test cannot continue."
    )

    response = client.post(
        LOGIN_ENDPOINT,
        json={
            "email": user["email"],
            "password": user["password"],
        },
    )

    assert response.status_code == 200, (
        "Valid login should return HTTP 200; "
        f"received HTTP {response.status_code}."
    )

    payload = response_json(response)

    assert_no_password_disclosure(payload, user["password"])


def test_login_with_incorrect_password_is_rejected(
    client: TestClient,
) -> None:
    """An incorrect password must not authenticate the user."""
    user = make_test_user()

    registration = client.post(REGISTER_ENDPOINT, json=user)

    assert registration.status_code in SUCCESS_STATUS_CODES, (
        "User setup failed; invalid-password test cannot continue."
    )

    response = client.post(
        LOGIN_ENDPOINT,
        json={
            "email": user["email"],
            "password": "Definitely-Wrong-Password-2026!",
        },
    )

    assert response.status_code in {400, 401, 422}, (
        "Incorrect credentials should be rejected; "
        f"received HTTP {response.status_code}."
    )


def test_login_with_unknown_email_is_rejected(
    client: TestClient,
) -> None:
    """An unknown account must not authenticate successfully."""
    user = make_test_user()

    response = client.post(
        LOGIN_ENDPOINT,
        json={
            "email": user["email"],
            "password": user["password"],
        },
    )

    assert response.status_code in {400, 401, 403, 404, 422}, (
        "Unknown credentials should be rejected; "
        f"received HTTP {response.status_code}."
    )


def test_login_rejects_missing_credentials(
    client: TestClient,
) -> None:
    """Login must reject missing credentials."""
    response = client.post(LOGIN_ENDPOINT, json={})

    assert response.status_code in {400, 401, 422}, (
        "Missing credentials should be rejected; "
        f"received HTTP {response.status_code}."
    )


def test_login_response_does_not_expose_password(
    client: TestClient,
) -> None:
    """A successful authentication response must not return passwords."""
    user = make_test_user()

    registration = client.post(REGISTER_ENDPOINT, json=user)

    assert registration.status_code in SUCCESS_STATUS_CODES, (
        "User setup failed; response-security test cannot continue."
    )

    response = client.post(
        LOGIN_ENDPOINT,
        json={
            "email": user["email"],
            "password": user["password"],
        },
    )

    assert response.status_code == 200

    payload = response_json(response)

    assert_no_password_disclosure(payload, user["password"])


# ---------------------------------------------------------------------------
# Access-control tests
# ---------------------------------------------------------------------------

def test_protected_profile_rejects_missing_token(
    client: TestClient,
) -> None:
    """A protected profile endpoint must reject unauthenticated requests."""
    response = client.get(CURRENT_USER_ENDPOINT)

    assert response.status_code in {401, 403}, (
        "Protected profile endpoint must require authentication; "
        f"received HTTP {response.status_code}."
    )


def test_protected_profile_rejects_invalid_bearer_token(
    client: TestClient,
) -> None:
    """A malformed or invalid bearer token must not grant access."""
    response = client.get(
        CURRENT_USER_ENDPOINT,
        headers={
            "Authorization": "Bearer invalid.test.token",
        },
    )

    assert response.status_code in {401, 403}, (
        "Invalid bearer token must not grant access; "
        f"received HTTP {response.status_code}."
    )


def test_authenticated_user_can_access_own_profile(
    client: TestClient,
) -> None:
    """
    A user with a valid access token can retrieve their own profile.

    This test requires the login endpoint to return a conventional
    bearer access token and the profile endpoint to return the user.
    """
    user = make_test_user()

    registration = client.post(REGISTER_ENDPOINT, json=user)

    assert registration.status_code in SUCCESS_STATUS_CODES, (
        "User setup failed; authenticated-profile test cannot continue."
    )

    login_response = client.post(
        LOGIN_ENDPOINT,
        json={
            "email": user["email"],
            "password": user["password"],
        },
    )

    assert login_response.status_code == 200, (
        "Valid login failed; authenticated-profile test cannot continue."
    )

    token = extract_access_token(response_json(login_response))

    assert token is not None, (
        "Login response did not contain a recognized access-token field. "
        "Adapt extract_access_token() to your existing response schema."
    )

    profile_response = client.get(
        CURRENT_USER_ENDPOINT,
        headers={"Authorization": f"Bearer {token}"},
    )

    assert profile_response.status_code == 200, (
        "Authenticated profile request should succeed; "
        f"received HTTP {profile_response.status_code}."
    )

    profile = response_json(profile_response)

    # Support APIs that return either a user object directly or under "data".
    profile_data = profile.get("data", profile)

    assert isinstance(profile_data, Mapping), (
        "Expected a user object in the profile response."
    )

    returned_email = profile_data.get("email")

    assert returned_email is not None, (
        "Profile response did not contain an email field."
    )

    assert str(returned_email).casefold() == user["email"].casefold(), (
        "The authenticated profile must belong to the logged-in user."
    )

    assert_no_password_disclosure(profile, user["password"])
