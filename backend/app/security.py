"""
SmartTrip Ethiopia
File: backend/app/security.py

Security utilities for the FastAPI backend:
- Argon2 password hashing
- Password verification and hash upgrades
- JWT access and refresh tokens
- JWT claim and token-type validation
- Token expiration, issuer, and audience validation
- Secure token fingerprints and opaque-token generation

Compatible with:
- Python 3.13+
- PyJWT
- pwdlib[argon2]
- Pydantic Settings

This module does not create database tables or manage user sessions.
"""

from __future__ import annotations

import hashlib
import os
import secrets
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any
from uuid import UUID

import jwt
from jwt import InvalidTokenError
from pydantic import SecretStr
from pwdlib import PasswordHash

from app.config import settings


# ============================================================
# 1. PASSWORD HASHING
# ============================================================

_password_hasher = PasswordHash.recommended()


def hash_password(password: str) -> str:
    """Hash a password using the configured secure password hasher."""
    if not isinstance(password, str):
        raise TypeError("Password must be a string.")

    if not password:
        raise ValueError("Password cannot be empty.")

    if len(password) > 128:
        raise ValueError("Password exceeds the maximum supported length.")

    return _password_hasher.hash(password)


def verify_password(plain_password: str, password_hash: str) -> bool:
    """Verify a password against a stored password hash."""
    if (
        not isinstance(plain_password, str)
        or not isinstance(password_hash, str)
        or not plain_password
        or not password_hash
        or len(plain_password) > 128
    ):
        return False

    try:
        verified, _updated_hash = _password_hasher.verify_and_update(
            plain_password,
            password_hash,
        )
        return verified
    except (ValueError, TypeError):
        return False


def verify_password_and_update(
    plain_password: str,
    password_hash: str,
) -> tuple[bool, str | None]:
    """
    Verify a password and return a replacement hash if an upgrade is needed.

    Returns:
        (verified, replacement_hash)
    """
    if (
        not isinstance(plain_password, str)
        or not isinstance(password_hash, str)
        or not plain_password
        or not password_hash
        or len(plain_password) > 128
    ):
        return False, None

    try:
        verified, replacement_hash = _password_hasher.verify_and_update(
            plain_password,
            password_hash,
        )
        return verified, replacement_hash if verified else None
    except (ValueError, TypeError):
        return False, None


# ============================================================
# 2. CONFIGURATION HELPERS
# ============================================================

def _read_dotenv_secret(key_name: str) -> str | None:
    """Read a secret value from backend/.env if present."""
    env_path = Path(__file__).resolve().parents[1] / ".env"
    if not env_path.is_file():
        return None

    target = key_name.strip().upper()
    try:
        for raw_line in env_path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            if k.strip().upper() == target:
                val = v.strip().strip('"').strip("'")
                if val:
                    return val
    except OSError:
        return None

    return None


def _get_setting(*names: str, default: Any = None) -> Any:
    """Return the first available non-empty application setting."""
    for name in names:
        value = getattr(settings, name, None)

        if value is None:
            continue

        if isinstance(value, SecretStr):
            if value.get_secret_value() != "":
                return value
            continue

        if value != "":
            return value

    return default


def _jwt_secret() -> str:
    """
    Return the JWT signing secret as a regular string.

    Supports Pydantic SecretStr and regular strings.
    Does not use an insecure hard-coded fallback.
    """
    value = _get_setting(
        "jwt_secret_key",
        "secret_key",
        "jwt_secret",
        "secret",
    )

    if isinstance(value, SecretStr):
        value = value.get_secret_value()

    if not isinstance(value, str) or len(value) < 32:
        for env_key in ("SECRET_KEY", "JWT_SECRET_KEY", "JWT_SECRET", "SECRET"):
            env_val = (os.environ.get(env_key) or "").strip()
            if len(env_val) >= 32:
                value = env_val
                break
            dotenv_val = _read_dotenv_secret(env_key)
            if dotenv_val and len(dotenv_val) >= 32:
                value = dotenv_val
                break

    if not isinstance(value, str) or len(value) < 32:
        raise RuntimeError(
            "A JWT signing secret of at least 32 characters must be "
            "configured through app.config.settings."
        )

    return value


def _jwt_algorithm() -> str:
    """Return the configured JWT signing algorithm."""
    algorithm = _get_setting(
        "jwt_algorithm",
        "algorithm",
        default="HS256",
    )

    if algorithm not in {"HS256", "HS384", "HS512"}:
        raise RuntimeError(
            "Unsupported JWT algorithm. Configure HS256, HS384, or HS512."
        )

    return algorithm


def _access_token_minutes() -> int:
    """Read and validate the access-token lifetime in minutes."""
    value = _get_setting(
        "access_token_expire_minutes",
        "access_token_minutes",
        "jwt_access_token_expire_minutes",
        default=15,
    )

    try:
        minutes = int(value)
    except (TypeError, ValueError) as exc:
        raise RuntimeError(
            "Access-token lifetime must be an integer."
        ) from exc

    if not 1 <= minutes <= 1440:
        raise RuntimeError(
            "Access-token lifetime must be between 1 and 1440 minutes."
        )

    return minutes


def _refresh_token_days() -> int:
    """Read and validate the refresh-token lifetime in days."""
    value = _get_setting(
        "refresh_token_expire_days",
        "refresh_token_days",
        "jwt_refresh_token_expire_days",
        default=7,
    )

    try:
        days = int(value)
    except (TypeError, ValueError) as exc:
        raise RuntimeError(
            "Refresh-token lifetime must be an integer."
        ) from exc

    if not 1 <= days <= 90:
        raise RuntimeError(
            "Refresh-token lifetime must be between 1 and 90 days."
        )

    return days


def _issuer() -> str | None:
    """Return the optional configured JWT issuer."""
    value = _get_setting("jwt_issuer", "token_issuer", "issuer")
    return str(value) if value else None


def _audience() -> str | None:
    """Return the optional configured JWT audience."""
    value = _get_setting("jwt_audience", "token_audience", "audience")
    return str(value) if value else None


# ============================================================
# 3. JWT CLAIM BUILDING
# ============================================================

def _normalize_subject(subject: str | UUID | int) -> str:
    """Normalize a stable user identifier for the JWT subject claim."""
    normalized = str(subject).strip()

    if not normalized:
        raise ValueError("Token subject cannot be empty.")

    if len(normalized) > 255:
        raise ValueError("Token subject is too long.")

    return normalized


def _build_token(
    subject: str | UUID | int,
    token_type: str,
    lifetime: timedelta,
    *,
    additional_claims: dict[str, Any] | None = None,
) -> str:
    """Create a signed JWT with standard identity and time claims."""
    if token_type not in {"access", "refresh"}:
        raise ValueError("Invalid token type.")

    if lifetime <= timedelta(0):
        raise ValueError("Token lifetime must be positive.")

    now = datetime.now(timezone.utc)
    expires_at = now + lifetime

    claims: dict[str, Any] = {
        "sub": _normalize_subject(subject),
        "type": token_type,
        "iat": now,
        "nbf": now,
        "exp": expires_at,
        "jti": secrets.token_urlsafe(32),
    }

    issuer = _issuer()
    audience = _audience()

    if issuer:
        claims["iss"] = issuer

    if audience:
        claims["aud"] = audience

    protected_claims = {
        "sub",
        "type",
        "iat",
        "nbf",
        "exp",
        "jti",
        "iss",
        "aud",
    }

    if additional_claims:
        conflicts = protected_claims.intersection(additional_claims)

        if conflicts:
            raise ValueError(
                "Additional claims cannot override protected JWT claims: "
                + ", ".join(sorted(conflicts))
            )

        claims.update(additional_claims)

    return jwt.encode(
        claims,
        _jwt_secret(),
        algorithm=_jwt_algorithm(),
    )


# ============================================================
# 4. ACCESS AND REFRESH TOKEN CREATION
# ============================================================

def create_access_token(
    subject: str | UUID | int,
    *,
    additional_claims: dict[str, Any] | None = None,
    expires_delta: timedelta | None = None,
) -> str:
    """Create a short-lived access token."""
    lifetime = (
        expires_delta
        if expires_delta is not None
        else timedelta(minutes=_access_token_minutes())
    )

    if lifetime <= timedelta(0) or lifetime > timedelta(days=1):
        raise ValueError(
            "Access-token lifetime must be positive and at most one day."
        )

    return _build_token(
        subject,
        "access",
        lifetime,
        additional_claims=additional_claims,
    )


def create_refresh_token(
    subject: str | UUID | int,
    *,
    additional_claims: dict[str, Any] | None = None,
    expires_delta: timedelta | None = None,
) -> str:
    """Create a refresh token intended for controlled renewal workflows."""
    lifetime = (
        expires_delta
        if expires_delta is not None
        else timedelta(days=_refresh_token_days())
    )

    if lifetime <= timedelta(0) or lifetime > timedelta(days=90):
        raise ValueError(
            "Refresh-token lifetime must be positive and at most 90 days."
        )

    return _build_token(
        subject,
        "refresh",
        lifetime,
        additional_claims=additional_claims,
    )


# ============================================================
# 5. JWT DECODING AND VALIDATION
# ============================================================

def decode_token(token: str) -> dict[str, Any]:
    """Decode a JWT and validate its signature and standard claims."""
    if not isinstance(token, str) or not token.strip():
        raise InvalidTokenError("Token is missing.")

    options = {
        "require": ["sub", "type", "iat", "nbf", "exp", "jti"],
        "verify_signature": True,
        "verify_exp": True,
        "verify_iat": True,
        "verify_nbf": True,
    }

    kwargs: dict[str, Any] = {
        "key": _jwt_secret(),
        "algorithms": [_jwt_algorithm()],
        "options": options,
        "leeway": 0,
    }

    issuer = _issuer()
    audience = _audience()

    if issuer:
        kwargs["issuer"] = issuer

    if audience:
        kwargs["audience"] = audience

    claims = jwt.decode(token, **kwargs)

    if not isinstance(claims.get("sub"), str) or not claims["sub"]:
        raise InvalidTokenError("Token subject is invalid.")

    if claims.get("type") not in {"access", "refresh"}:
        raise InvalidTokenError("Token type is invalid.")

    if not isinstance(claims.get("jti"), str) or not claims["jti"]:
        raise InvalidTokenError("Token identifier is invalid.")

    return claims


def decode_access_token(token: str) -> dict[str, Any]:
    """Decode a token only if it is a valid access token."""
    claims = decode_token(token)

    if claims.get("type") != "access":
        raise InvalidTokenError("An access token is required.")

    return claims


def decode_refresh_token(token: str) -> dict[str, Any]:
    """Decode a token only if it is a valid refresh token."""
    claims = decode_token(token)

    if claims.get("type") != "refresh":
        raise InvalidTokenError("A refresh token is required.")

    return claims


def get_token_subject(
    token: str,
    *,
    expected_type: str = "access",
) -> str:
    """Return the subject from a valid token of the expected type."""
    if expected_type == "access":
        claims = decode_access_token(token)
    elif expected_type == "refresh":
        claims = decode_refresh_token(token)
    else:
        raise ValueError(
            "expected_type must be 'access' or 'refresh'."
        )

    return claims["sub"]


# ============================================================
# 6. TOKEN FINGERPRINTS AND OPAQUE TOKENS
# ============================================================

def token_fingerprint(token: str) -> str:
    """Return a SHA-256 fingerprint for a high-entropy token."""
    if not isinstance(token, str) or not token:
        raise ValueError("Token cannot be empty.")

    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def generate_opaque_token() -> str:
    """Generate a cryptographically random opaque token."""
    return secrets.token_urlsafe(48)