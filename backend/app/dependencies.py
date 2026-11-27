
"""
SmartTrip Ethiopia — FastAPI dependencies.

Responsibilities:
- Authenticate requests using JWT access tokens.
- Load the authenticated user from PostgreSQL.
- Reject invalid tokens and unavailable accounts.
- Enforce role-based authorization.
- Provide reusable database and user dependencies.
"""

from __future__ import annotations

from collections.abc import Callable, Generator, Sequence
from typing import Annotated, Any
from uuid import UUID

import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import inspect
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import User
from app.security import decode_access_token


# ---------------------------------------------------------------------------
# HTTP authentication configuration
# ---------------------------------------------------------------------------

bearer_scheme = HTTPBearer(
    auto_error=False,
    scheme_name="SmartTripAccessToken",
    description="Enter a valid SmartTrip Ethiopia access token.",
)

DatabaseSession = Annotated[Session, Depends(get_db)]


# ---------------------------------------------------------------------------
# Standard HTTP exceptions
# ---------------------------------------------------------------------------

def authentication_error() -> HTTPException:
    """Return a consistent HTTP 401 response."""
    return HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Authentication required or access token is invalid.",
        headers={"WWW-Authenticate": "Bearer"},
    )


def permission_error() -> HTTPException:
    """Return a consistent HTTP 403 response."""
    return HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="You do not have permission to access this resource.",
    )


# ---------------------------------------------------------------------------
# Token subject and database user lookup
# ---------------------------------------------------------------------------

def _normalise_subject(subject: Any) -> str:
    """Validate and normalize a JWT subject."""
    if not isinstance(subject, str) or not subject.strip():
        raise authentication_error()

    return subject.strip()


def _find_user_by_id(db: Session, subject: str) -> User | None:
    """
    Load a user by primary key.

    SmartTrip user IDs are expected to be UUIDs. The fallback supports a
    non-UUID primary-key mapping if the existing model uses one.
    """
    try:
        primary_key_columns = inspect(User).primary_key

        if len(primary_key_columns) != 1:
            raise RuntimeError(
                "The User model must have exactly one primary-key column."
            )

        primary_key = primary_key_columns[0]
        python_type = primary_key.type.python_type

        if python_type is UUID:
            try:
                user_id: Any = UUID(subject)
            except ValueError:
                return None
        elif python_type is int:
            try:
                user_id = int(subject)
            except ValueError:
                return None
        else:
            user_id = subject

        return db.query(User).filter(primary_key == user_id).first()

    except (SQLAlchemyError, AttributeError, NotImplementedError):
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Unable to retrieve the user account.",
        ) from None


def _enum_value(value: Any) -> str:
    """Return a normalized string from a string or enum value."""
    raw_value = getattr(value, "value", value)
    return str(raw_value).strip().lower()


def _account_status(user: User) -> str:
    """Read the account status using the existing model's status field."""
    value = getattr(user, "account_status", None)

    # Compatibility fallback for models that call this field 'status'.
    if value is None:
        value = getattr(user, "status", None)

    return _enum_value(value) if value is not None else ""


def _ensure_account_available(user: User) -> None:
    """Prevent authentication with suspended or deactivated accounts."""
    account_status = _account_status(user)

    if account_status in {"suspended", "deactivated"}:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="This account is unavailable. Contact SmartTrip support.",
        )

    if account_status == "pending":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Your account is pending approval.",
        )

    if account_status != "active":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="This account is not active.",
        )


# ---------------------------------------------------------------------------
# Current authenticated user
# ---------------------------------------------------------------------------

def get_current_user(
    credentials: Annotated[
        HTTPAuthorizationCredentials | None,
        Depends(bearer_scheme),
    ],
    db: DatabaseSession,
) -> User:
    """
    Authenticate a request and return its database User.

    Expected HTTP header:
        Authorization: Bearer <access_token>

    The token must be an access token, not a refresh token.
    """
    if credentials is None:
        raise authentication_error()

    if credentials.scheme.lower() != "bearer":
        raise authentication_error()

    try:
        claims = decode_access_token(credentials.credentials)
    except (jwt.InvalidTokenError, ValueError, TypeError):
        raise authentication_error() from None

    if not isinstance(claims, dict):
        raise authentication_error()

    subject = _normalise_subject(claims.get("sub"))
    user = _find_user_by_id(db, subject)

    if user is None:
        raise authentication_error()

    _ensure_account_available(user)

    return user


CurrentUser = Annotated[User, Depends(get_current_user)]


# ---------------------------------------------------------------------------
# Role-based access control
# ---------------------------------------------------------------------------

VALID_ROLES = frozenset(
    {"passenger", "operator", "admin", "driver", "support"}
)


def _get_user_role(user: User) -> str:
    """Read and normalize the user's database role."""
    role = getattr(user, "role", None)

    if role is None:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="This account has no assigned role.",
        )

    normalized_role = _enum_value(role)

    if normalized_role not in VALID_ROLES:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="This account has an unrecognized role.",
        )

    return normalized_role


def require_roles(
    *allowed_roles: str,
) -> Callable[..., User]:
    """
    Create a dependency allowing only the specified roles.

    Examples:
        Depends(require_roles("admin"))
        Depends(require_roles("operator", "admin"))
    """
    normalized_roles = frozenset(
        role.strip().lower() for role in allowed_roles
    )

    if not normalized_roles:
        raise ValueError("At least one allowed role must be specified.")

    invalid_roles = normalized_roles - VALID_ROLES

    if invalid_roles:
        raise ValueError(
            f"Unknown SmartTrip roles: {', '.join(sorted(invalid_roles))}"
        )

    def role_checker(user: CurrentUser) -> User:
        if _get_user_role(user) not in normalized_roles:
            raise permission_error()

        return user

    return role_checker


# ---------------------------------------------------------------------------
# Convenient role-specific dependencies
# ---------------------------------------------------------------------------

def get_current_passenger(user: CurrentUser) -> User:
    """Allow passengers only."""
    if _get_user_role(user) != "passenger":
        raise permission_error()
    return user


def get_current_operator(user: CurrentUser) -> User:
    """Allow transport operators only."""
    if _get_user_role(user) != "operator":
        raise permission_error()
    return user


def get_current_driver(user: CurrentUser) -> User:
    """Allow drivers only."""
    if _get_user_role(user) != "driver":
        raise permission_error()
    return user


def get_current_support(user: CurrentUser) -> User:
    """Allow support staff only."""
    if _get_user_role(user) != "support":
        raise permission_error()
    return user


def get_current_admin(user: CurrentUser) -> User:
    """Allow administrators only."""
    if _get_user_role(user) != "admin":
        raise permission_error()
    return user


# ---------------------------------------------------------------------------
# Reusable aliases for FastAPI endpoint declarations
# ---------------------------------------------------------------------------

CurrentPassenger = Annotated[User, Depends(get_current_passenger)]
CurrentOperator = Annotated[User, Depends(get_current_operator)]
CurrentDriver = Annotated[User, Depends(get_current_driver)]
CurrentSupport = Annotated[User, Depends(get_current_support)]
CurrentAdmin = Annotated[User, Depends(get_current_admin)]

AdminOrOperator = Annotated[
    User,
    Depends(require_roles("admin", "operator")),
]

AdminOrSupport = Annotated[
    User,
    Depends(require_roles("admin", "support")),
]

TransportManagementUser = Annotated[
    User,
    Depends(require_roles("admin", "operator", "driver")),
]
