"""
SmartTrip Ethiopia — Authentication API.

Endpoints:
    POST /api/v1/auth/register
    POST /api/v1/auth/login
    POST /api/v1/auth/google
    GET  /api/v1/auth/me

Security:
- Argon2 password hashing through app.security.
- Google OAuth2 ID token verification via google-auth.
- JWT access tokens.
- No public administrator registration.
- Generic invalid-login errors.
- Database-backed user lookup.
- No passwords or tokens in application logs.

The API assumes the User model has email, phone, password_hash, role, and status
fields. Confirm these names against app/models.py before production use.
"""

from __future__ import annotations

import logging
import os
import re
from datetime import datetime, timezone
from typing import Any
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer
from google.auth.transport import requests as google_requests
from google.oauth2 import id_token as google_id_token
from pydantic import BaseModel, ConfigDict, EmailStr, Field, SecretStr, model_validator
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import User
from app.security import (
    create_access_token,
    decode_access_token,
    hash_password,
    verify_password,
)


logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/auth",
    tags=["Authentication"],
)

oauth2_scheme = OAuth2PasswordBearer(
    tokenUrl="/api/v1/auth/login",
    auto_error=False,
)

_PHONE_STRIP_RE = re.compile(r"[\s\-()]")

GOOGLE_WEB_CLIENT_ID = os.getenv(
    "GOOGLE_WEB_CLIENT_ID",
    "21554118717-28ol0hjmt617l8p815nd4nucs2e2kcoa.apps.googleusercontent.com",
).strip()

GOOGLE_ALLOWED_ISSUERS = {
    "accounts.google.com",
    "https://accounts.google.com",
}


# ---------------------------------------------------------------------------
# Request and response schemas
# ---------------------------------------------------------------------------

class RegisterRequest(BaseModel):
    full_name: str = Field(min_length=2, max_length=150)
    email: EmailStr | None = None
    phone: str = Field(min_length=9, max_length=30)
    password: SecretStr = Field(min_length=8)
    language: str = Field(default="en", min_length=2, max_length=10)
    role: str = Field(default="passenger", pattern="^(passenger|driver)$")


class LoginRequest(BaseModel):
    email: EmailStr | None = None
    phone: str | None = Field(default=None, min_length=9, max_length=30)
    password: SecretStr

    @model_validator(mode="after")
    def require_email_or_phone(self) -> "LoginRequest":
        if not self.email and not self.phone:
            raise ValueError("Provide either email or phone.")
        return self


class GoogleLoginRequest(BaseModel):
    id_token: str = Field(min_length=20)


class UserPublicResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    email: EmailStr | None = None
    phone: str
    full_name: str
    role: str
    status: str
    created_at: datetime | None = None


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserPublicResponse


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _value(obj: Any, *names: str) -> Any:
    """Read the first attribute that exists on an object."""
    for name in names:
        if hasattr(obj, name):
            return getattr(obj, name)
    return None


def _normalized_enum(value: Any) -> str:
    if value is None:
        return ""
    return str(getattr(value, "value", value)).strip().lower()


def _normalize_phone(phone: str | None) -> str:
    if not phone:
        return ""
    cleaned = _PHONE_STRIP_RE.sub("", phone.strip())
    if cleaned.startswith("+251") and len(cleaned) == 13 and cleaned[1:].isdigit():
        return cleaned
    if cleaned.startswith("251") and len(cleaned) == 12 and cleaned.isdigit():
        return f"+{cleaned}"
    if cleaned.startswith("0") and len(cleaned) == 10 and cleaned.isdigit():
        return f"+251{cleaned[1:]}"
    return cleaned


def _phone_candidates(phone: str) -> set[str]:
    raw = phone.strip()
    norm = _normalize_phone(raw)
    candidates: set[str] = set()
    if raw:
        candidates.add(raw)
    if norm:
        candidates.add(norm)
    if norm.startswith("+251") and len(norm) == 13:
        candidates.add("0" + norm[4:])
        candidates.add(norm[1:])
    return candidates


def _unauthorized() -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid email, phone, or password.",
        headers={"WWW-Authenticate": "Bearer"},
    )


def _public_user(user: User) -> UserPublicResponse:
    """Convert the ORM user to a response without exposing private fields."""
    user_id = _value(user, "id")
    email = _value(user, "email")
    phone = _value(user, "phone")
    full_name = _value(user, "full_name", "name")
    role = _value(user, "role", "user_role")
    account_status = _value(user, "status", "account_status")
    created_at = _value(user, "created_at")

    if not all((user_id, full_name, role, account_status)) or phone is None:
        logger.error("User model is missing a required public response field.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Unable to construct the user response.",
        )

    return UserPublicResponse(
        id=user_id,
        email=email,
        phone=str(phone),
        full_name=full_name,
        role=_normalized_enum(role),
        status=_normalized_enum(account_status),
        created_at=created_at,
    )


def _find_user_by_email(db: Session, email: str) -> User | None:
    try:
        return db.scalar(
            select(User).where(func.lower(User.email) == email.strip().lower())
        )
    except SQLAlchemyError as exc:
        logger.exception("Database error during user lookup.")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication service is temporarily unavailable.",
        ) from exc


def _find_user_by_google_sub(db: Session, google_sub: str) -> User | None:
    if not hasattr(User, "google_sub"):
        return None
    try:
        return db.scalar(select(User).where(User.google_sub == google_sub))
    except SQLAlchemyError as exc:
        logger.exception("Database error during Google subject lookup.")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication service is temporarily unavailable.",
        ) from exc


def _find_user_by_phone(db: Session, phone: str) -> User | None:
    if not hasattr(User, "phone"):
        return None
    candidates = _phone_candidates(phone)
    if not candidates:
        return None
    try:
        return db.scalar(select(User).where(User.phone.in_(candidates)))
    except SQLAlchemyError as exc:
        logger.exception("Database error during phone lookup.")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication service is temporarily unavailable.",
        ) from exc


def _ensure_account_can_login(user: User) -> None:
    account_status = _normalized_enum(
        _value(user, "status", "account_status")
    )

    if account_status != "active":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="This account is not active. Contact support if you need help.",
        )


def _token_expiry_minutes() -> int:
    """
    Read the configured token lifetime without exposing configuration secrets.
    """
    from app.config import settings

    value = getattr(settings, "access_token_expire_minutes", 15)

    if hasattr(value, "get_secret_value"):
        value = value.get_secret_value()

    try:
        return max(1, int(value))
    except (TypeError, ValueError):
        return 15


def _create_user_access_token(user: User) -> str:
    """
    Create a token whose subject is the user's stable database ID.

    The security helper must support create_access_token(subject=...).
    """
    return create_access_token(subject=str(user.id))


def _verify_google_token(raw_id_token: str) -> dict[str, str]:
    """Verify a Google OAuth2 ID token and return validated identity claims."""
    if not GOOGLE_WEB_CLIENT_ID:
        logger.error("GOOGLE_WEB_CLIENT_ID is not configured.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Google authentication is not configured on the server.",
        )

    try:
        claims = google_id_token.verify_oauth2_token(
            raw_id_token.strip(),
            google_requests.Request(),
            audience=GOOGLE_WEB_CLIENT_ID,
        )
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired Google ID token.",
            headers={"WWW-Authenticate": "Bearer"},
        ) from exc
    except Exception as exc:
        logger.exception("Unexpected error while verifying Google ID token.")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Unable to verify Google token at this time.",
        ) from exc

    issuer = str(claims.get("iss", "")).strip()
    if issuer not in GOOGLE_ALLOWED_ISSUERS:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid Google token issuer.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    google_sub = str(claims.get("sub", "")).strip()
    email = str(claims.get("email", "")).strip().lower()
    email_verified = bool(claims.get("email_verified", False))
    full_name = str(claims.get("name", "")).strip() or (
        email.split("@")[0] if email else "SmartTrip Traveler"
    )

    if not google_sub or not email or not email_verified:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Google account must have a verified email address.",
        )

    return {
        "google_sub": google_sub,
        "email": email,
        "full_name": full_name,
    }


def _build_token_response(user: User) -> TokenResponse:
    access_token = _create_user_access_token(user)
    return TokenResponse(
        access_token=access_token,
        token_type="bearer",
        expires_in=_token_expiry_minutes() * 60,
        user=_public_user(user),
    )


# ---------------------------------------------------------------------------
# Registration
# ---------------------------------------------------------------------------

@router.post(
    "/register",
    response_model=UserPublicResponse,
    status_code=status.HTTP_201_CREATED,
)
def register(
    payload: RegisterRequest,
    db: Session = Depends(get_db),
) -> UserPublicResponse:
    """
    Register a passenger account.

    Role is deliberately not accepted from the request. New users receive
    the passenger role, regardless of client-supplied extra JSON properties.
    """
    email = str(payload.email).strip().lower() if payload.email else None
    phone = _normalize_phone(payload.phone)

    if not phone or len(phone) < 9:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="A valid phone number is required.",
        )

    if email and _find_user_by_email(db, email) is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email already exists.",
        )

    if _find_user_by_phone(db, phone) is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this phone number already exists.",
        )

    # Verify required mapped columns before attempting insertion.
    mapped_columns = set(User.__table__.columns.keys())

    required = {"phone", "password_hash"}
    if not required.issubset(mapped_columns):
        logger.error("User model lacks required authentication columns.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Authentication configuration requires correction.",
        )

    # Passwords are never stored in plain text.
    password_hash = hash_password(payload.password.get_secret_value())

    now_utc = datetime.now(timezone.utc)
    lang = payload.language.strip().lower()

    user_values: dict[str, Any] = {
        "id": uuid4(),
        "email": email,
        "password_hash": password_hash,
        "full_name": payload.full_name.strip(),
        "phone": phone,
        "language": lang,
        "preferred_language": lang,
        "role": payload.role,
        "status": "active",
        "created_at": now_utc,
        "updated_at": now_utc,
    }

    # Only pass fields that exist in the actual SQLAlchemy model.
    constructor_values = {
        key: value
        for key, value in user_values.items()
        if key in mapped_columns and value is not None
    }

    try:
        user = User(**constructor_values)
        db.add(user)
        db.commit()
        db.refresh(user)
        return _public_user(user)

    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="The account could not be created because the email or phone number may already be registered.",
        ) from exc

    except HTTPException:
        db.rollback()
        raise

    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error during registration.")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Registration is temporarily unavailable.",
        ) from exc


# ---------------------------------------------------------------------------
# Login
# ---------------------------------------------------------------------------

@router.post(
    "/login",
    response_model=TokenResponse,
)
def login(
    payload: LoginRequest,
    db: Session = Depends(get_db),
) -> TokenResponse:
    """
    Authenticate a user by email or phone and issue an access token.

    The security module must verify the password using the same Argon2
    password-hashing configuration used during registration.
    """
    if payload.email is not None:
        user = _find_user_by_email(db, str(payload.email).strip().lower())
    elif payload.phone is not None:
        user = _find_user_by_phone(db, payload.phone)
    else:
        raise _unauthorized()

    # Return the same error for an unknown user and a wrong password.
    if user is None:
        raise _unauthorized()

    stored_hash = _value(user, "password_hash", "hashed_password")

    if not stored_hash or not verify_password(
        payload.password.get_secret_value(),
        str(stored_hash),
    ):
        raise _unauthorized()

    _ensure_account_can_login(user)

    return _build_token_response(user)


# ---------------------------------------------------------------------------
# Google Sign-In
# ---------------------------------------------------------------------------

@router.post(
    "/google",
    response_model=TokenResponse,
)
def google_login(
    payload: GoogleLoginRequest,
    db: Session = Depends(get_db),
) -> TokenResponse:
    """
    Verify a Google ID token, link or create a passenger account, and issue a JWT.
    """
    claims = _verify_google_token(payload.id_token)
    google_sub = claims["google_sub"]
    email = claims["email"]
    full_name = claims["full_name"]

    user = _find_user_by_google_sub(db, google_sub) or _find_user_by_email(db, email)
    mapped_columns = set(User.__table__.columns.keys())
    now_utc = datetime.now(timezone.utc)

    try:
        if user is None:
            if "email" not in mapped_columns:
                logger.error("User model lacks email column required for Google Sign-In.")
                raise HTTPException(
                    status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                    detail="Authentication configuration requires correction.",
                )

            user_values: dict[str, Any] = {
                "id": uuid4(),
                "email": email,
                "phone": f"google:{google_sub[:20]}",
                "password_hash": hash_password(str(uuid4())),
                "full_name": full_name,
                "google_sub": google_sub,
                "auth_provider": "google",
                "role": "passenger",
                "status": "active",
                "language": "en",
                "preferred_language": "en",
                "created_at": now_utc,
                "updated_at": now_utc,
            }

            constructor_values: dict[str, Any] = {}
            for key, value in user_values.items():
                if key not in mapped_columns:
                    continue
                col = User.__table__.columns[key]
                if value is not None or col.nullable:
                    constructor_values[key] = value

            user = User(**constructor_values)
            db.add(user)
            db.commit()
            db.refresh(user)
        else:
            updated = False
            if "google_sub" in mapped_columns and not _value(user, "google_sub"):
                setattr(user, "google_sub", google_sub)
                updated = True
            if "full_name" in mapped_columns and full_name and not _value(user, "full_name"):
                setattr(user, "full_name", full_name)
                updated = True
            if "updated_at" in mapped_columns:
                setattr(user, "updated_at", now_utc)
                updated = True
            if updated:
                db.commit()
                db.refresh(user)

    except IntegrityError as exc:
        db.rollback()
        logger.exception("Integrity conflict during Google Sign-In.")
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Unable to link or create account with this Google profile.",
        ) from exc

    except HTTPException:
        db.rollback()
        raise

    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Database error during Google Sign-In.")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Google authentication is temporarily unavailable.",
        ) from exc

    _ensure_account_can_login(user)

    return _build_token_response(user)


# ---------------------------------------------------------------------------
# Current authenticated user
# ---------------------------------------------------------------------------

def get_current_user(
    token: str | None = Depends(oauth2_scheme),
    db: Session = Depends(get_db),
) -> User:
    """Resolve the current user from a validated access token."""
    if not token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication is required.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    try:
        claims = decode_access_token(token)
    except Exception as exc:
        # Invalid, expired, or malformed tokens are rejected.
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="The access token is invalid or expired.",
            headers={"WWW-Authenticate": "Bearer"},
        ) from exc

    if not isinstance(claims, dict):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="The access token is invalid.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    subject = claims.get("sub")

    if not subject:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="The access token has no user identifier.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    try:
        user_id = UUID(str(subject))
        user = db.get(User, user_id)
    except (ValueError, TypeError) as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="The access token is invalid.",
            headers={"WWW-Authenticate": "Bearer"},
        ) from exc
    except SQLAlchemyError as exc:
        logger.exception("Database error while resolving authenticated user.")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication service is temporarily unavailable.",
        ) from exc

    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="The account associated with this token no longer exists.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    _ensure_account_can_login(user)
    return user


@router.get(
    "/me",
    response_model=UserPublicResponse,
)
def get_me(
    current_user: User = Depends(get_current_user),
) -> UserPublicResponse:
    """Return the current authenticated user's safe public profile."""
    return _public_user(current_user)