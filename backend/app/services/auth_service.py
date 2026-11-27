
"""
SmartTrip Ethiopia — Authentication service.

Responsibilities:
- Register passenger accounts.
- Authenticate users by email or phone.
- Hash and verify passwords securely.
- Issue access and refresh JWTs.
- Refresh access tokens.
- Update last-login timestamps.
"""

from __future__ import annotations

from datetime import datetime, timezone
from typing import Any
from uuid import UUID

import jwt
from fastapi import HTTPException, status
from sqlalchemy import func, or_, select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.config import settings
from app.models import User
from app.schemas import (
    TokenResponse,
    UserLoginRequest,
    UserRegisterRequest,
    UserResponse,
)
from app.security import (
    create_access_token,
    create_refresh_token,
    decode_refresh_token,
    hash_password,
    verify_password_and_update,
)


# ---------------------------------------------------------------------------
# HTTP errors
# ---------------------------------------------------------------------------

def _invalid_credentials() -> HTTPException:
    """Use one generic error to avoid revealing whether an account exists."""
    return HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid email/phone or password.",
        headers={"WWW-Authenticate": "Bearer"},
    )


def _account_unavailable() -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="This account cannot currently sign in.",
    )


def _database_error() -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail="The authentication service is temporarily unavailable.",
    )


# ---------------------------------------------------------------------------
# User and account helpers
# ---------------------------------------------------------------------------

def _enum_value(value: Any) -> str:
    """Normalize either a Python enum or a string."""
    return str(getattr(value, "value", value)).strip().lower()


def _ensure_active_user(user: User) -> None:
    """Allow authentication only for active accounts."""
    account_status = _enum_value(user.status)

    if account_status != "active":
        if account_status == "pending":
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Your account is pending approval or verification.",
            )

        raise _account_unavailable()


def _get_user_by_identifier(
    db: Session,
    identifier: str,
) -> User | None:
    """Find a user by email address or phone number."""
    value = identifier.strip()

    if not value:
        return None

    statement = select(User).where(
        User.deleted_at.is_(None),
        or_(
            func.lower(User.email) == value.lower(),
            User.phone == value,
        ),
    )

    return db.scalar(statement)


def _get_user_by_id(db: Session, user_id: UUID) -> User | None:
    """Retrieve a non-deleted user by UUID."""
    statement = select(User).where(
        User.id == user_id,
        User.deleted_at.is_(None),
    )
    return db.scalar(statement)


def _user_response(user: User) -> UserResponse:
    """Convert an ORM user into the public response schema."""
    return UserResponse.model_validate(user, from_attributes=True)


# ---------------------------------------------------------------------------
# Token creation
# ---------------------------------------------------------------------------

def _build_token_response(user: User) -> TokenResponse:
    """Create an access token and a refresh token for an authenticated user."""
    access_token = create_access_token(subject=user.id)
    refresh_token = create_refresh_token(subject=user.id)

    return TokenResponse(
        access_token=access_token,
        refresh_token=refresh_token,
        token_type="bearer",
        expires_in=settings.access_token_expire_minutes * 60,
        user=_user_response(user),
    )


# ---------------------------------------------------------------------------
# Registration
# ---------------------------------------------------------------------------

def register_user(
    db: Session,
    payload: UserRegisterRequest,
) -> TokenResponse:
    """
    Register a new passenger account.

    Registration creates a passenger account with active status. If your
    product requires email/phone verification before login, change this flow
    to create pending accounts and activate them after verification.
    """
    email = payload.email.strip().lower() if payload.email else None
    phone = payload.phone.strip()

    if email:
        existing_email = db.scalar(
            select(User.id).where(
                func.lower(User.email) == email,
                User.deleted_at.is_(None),
            )
        )
        if existing_email is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="An account with this email already exists.",
            )

    existing_phone = db.scalar(
        select(User.id).where(
            User.phone == phone,
            User.deleted_at.is_(None),
        )
    )
    if existing_phone is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this phone number already exists.",
        )

    user = User(
        full_name=payload.full_name.strip(),
        email=email,
        phone=phone,
        password_hash=hash_password(payload.password),
        role="passenger",
        status="active",
        preferred_language=payload.preferred_language,
    )

    try:
        db.add(user)
        db.commit()
        db.refresh(user)

    except IntegrityError:
        db.rollback()
        # A concurrent request may have registered the same email or phone.
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email or phone already exists.",
        ) from None

    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None

    try:
        return _build_token_response(user)
    except Exception:
        # The account has already been saved. Do not pretend registration
        # was rolled back if token generation fails.
        raise


# ---------------------------------------------------------------------------
# Login
# ---------------------------------------------------------------------------

def authenticate_user(
    db: Session,
    payload: UserLoginRequest,
) -> TokenResponse:
    """Authenticate with an email address or phone number and password."""
    try:
        user = _get_user_by_identifier(db, payload.identifier)

        if user is None:
            raise _invalid_credentials()

        password_valid, upgraded_hash = verify_password_and_update(
            payload.password,
            user.password_hash,
        )

        if not password_valid:
            raise _invalid_credentials()

        _ensure_active_user(user)

        # Upgrade older password hashes when the hashing library recommends it.
        if upgraded_hash:
            user.password_hash = upgraded_hash

        user.last_login_at = datetime.now(timezone.utc)

        db.commit()
        db.refresh(user)

        return _build_token_response(user)

    except HTTPException:
        raise

    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None


# ---------------------------------------------------------------------------
# Refresh access tokens
# ---------------------------------------------------------------------------

def refresh_user_tokens(
    db: Session,
    refresh_token: str,
) -> TokenResponse:
    """
    Validate a refresh token and issue a new token pair.

    Important: this implementation verifies JWT claims and account status.
    It does not persist refresh-token sessions or revoke previously issued
    refresh tokens. Database-backed token rotation and revocation should be
    added when a refresh-token/session table is available.
    """
    try:
        claims = decode_refresh_token(refresh_token)

        subject = claims.get("sub")
        if not isinstance(subject, str) or not subject.strip():
            raise _invalid_credentials()

        try:
            user_id = UUID(subject)
        except ValueError:
            raise _invalid_credentials() from None

        user = _get_user_by_id(db, user_id)

        if user is None:
            raise _invalid_credentials()

        _ensure_active_user(user)

        return _build_token_response(user)

    except HTTPException:
        raise

    except (jwt.InvalidTokenError, ValueError, TypeError, KeyError):
        raise _invalid_credentials() from None

    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None


# ---------------------------------------------------------------------------
# User lookup for authentication workflows
# ---------------------------------------------------------------------------

def get_user_for_authentication(
    db: Session,
    user_id: UUID,
) -> User:
    """Retrieve an active, non-deleted user for a protected workflow."""
    try:
        user = _get_user_by_id(db, user_id)

        if user is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User account not found.",
            )

        _ensure_active_user(user)
        return user

    except HTTPException:
        raise

    except SQLAlchemyError:
        db.rollback()
        raise _database_error() from None
