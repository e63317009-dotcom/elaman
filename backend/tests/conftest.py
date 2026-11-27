
"""
SmartTrip Ethiopia — Shared Pytest Fixtures
============================================

Purpose:
    Provide reusable, isolated test infrastructure for the FastAPI backend.

Architecture:
    - FastAPI TestClient
    - pytest fixtures
    - In-memory user persistence for authentication API tests
    - FastAPI dependency overrides
    - SQLAlchemy ORM User model
    - No intentional writes to the development PostgreSQL database

Security and reliability:
    - Uses synthetic test users only.
    - Uses a test-only JWT signing secret.
    - Does not print passwords, access tokens, or database credentials.
    - Restores patched settings and dependency overrides after each test.
    - Does not create tables or run database migrations.

Important:
    These fixtures are not a replacement for PostgreSQL integration tests.
    Run integration tests only against a separately configured test database.
"""

from __future__ import annotations

from collections.abc import Iterator
from datetime import datetime, timezone
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from pydantic import SecretStr


@pytest.fixture
def client(monkeypatch: pytest.MonkeyPatch) -> Iterator[TestClient]:
    """
    Provide a FastAPI TestClient with isolated in-memory user persistence.

    Supports registration, login, authenticated profile, and access-control
    tests without intentionally connecting to PostgreSQL.
    """
    # Import settings first so the same settings object used by security.py
    # receives the test-only secret.
    from app.config import settings

    # This secret is for automated tests only. Never use it in production.
    # pytest monkeypatch restores the original setting after each test.
    monkeypatch.setattr(
        settings,
        "secret_key",
        SecretStr("smarttrip-test-only-jwt-secret-2026-not-for-production"),
    )

    from app.api import auth as auth_api
    from app.database import get_db
    from app.main import app
    from app.models import User

    # Each test receives its own isolated user registry.
    users_by_email: dict[str, User] = {}
    users_by_id: dict[UUID, User] = {}

    class InMemorySession:
        """
        Minimal in-memory substitute for the SQLAlchemy session.

        Implements only the operations needed by current authentication
        endpoints. It is not a general SQLAlchemy emulator.
        """

        def add(self, instance: User) -> None:
            """Register a synthetic user in the in-memory store."""
            if not isinstance(instance, User):
                raise TypeError(
                    "InMemorySession only supports the User model."
                )

            if getattr(instance, "id", None) is None:
                instance.id = uuid4()

            if getattr(instance, "created_at", None) is None:
                instance.created_at = datetime.now(timezone.utc)

            user_id = instance.id
            email = getattr(instance, "email", None)

            if user_id is not None:
                users_by_id[user_id] = instance

            if email:
                normalized_email = str(email).strip().casefold()
                users_by_email[normalized_email] = instance

        def commit(self) -> None:
            """Accept in-memory changes without a database commit."""
            return None

        def refresh(self, instance: User) -> None:
            """No refresh is required for in-memory objects."""
            return None

        def rollback(self) -> None:
            """No database transaction exists to roll back."""
            return None

        def close(self) -> None:
            """No external database connection exists to close."""
            return None

        def get(self, model: type, identity: object) -> User | None:
            """Retrieve a stored user by UUID."""
            if model is not User:
                return None

            try:
                user_id = (
                    identity
                    if isinstance(identity, UUID)
                    else UUID(str(identity))
                )
            except (TypeError, ValueError, AttributeError):
                return None

            return users_by_id.get(user_id)

    def find_user_by_email(
        _db: object,
        email: str,
    ) -> User | None:
        """Look up a user without executing a SQL query."""
        normalized_email = str(email).strip().casefold()
        return users_by_email.get(normalized_email)

    def override_get_db() -> Iterator[InMemorySession]:
        """Provide an isolated in-memory session to FastAPI dependencies."""
        yield InMemorySession()

    # Preserve dependency overrides that existed before this fixture.
    original_overrides = app.dependency_overrides.copy()

    # Override database access only for this test.
    app.dependency_overrides[get_db] = override_get_db

    # Replace only the authentication API's email lookup helper.
    monkeypatch.setattr(
        auth_api,
        "_find_user_by_email",
        find_user_by_email,
    )

    test_client = TestClient(app)

    try:
        yield test_client
    finally:
        # Close the HTTP client and restore the application's prior state.
        test_client.close()
        app.dependency_overrides.clear()
        app.dependency_overrides.update(original_overrides)
