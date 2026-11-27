"""
SmartTrip Ethiopia — Central Application Configuration
======================================================

File:
    backend/app/config.py

Responsibilities:
- Validate environment-specific application settings.
- Configure PostgreSQL 18 connection parameters cleanly.
- Provide safe SQLAlchemy connection URL construction.
- Centralize authentication and JWT token configuration.
- Configure payment gateway and Ethiopian bank/wallet settings.
- Configure CORS, logging, API metadata, and pagination.
- Enforce production security guardrails.

Architecture Compatibility:
    backend/.env    -> Environment variables loaded automatically
    main.py         -> settings, configure_logging
    database.py     -> settings.database_url, settings.sqlalchemy_engine_options
    security.py     -> settings.secret_key, settings.jwt_algorithm, token expiry
    dependencies.py -> get_settings, settings
"""

from __future__ import annotations

import logging
import re
from functools import lru_cache
from pathlib import Path
from typing import Annotated, Literal
from urllib.parse import urlsplit

from pydantic import (
    AliasChoices,
    Field,
    SecretStr,
    field_validator,
    model_validator,
)
from pydantic_settings import BaseSettings, SettingsConfigDict
from sqlalchemy.engine import URL, make_url


# ---------------------------------------------------------------------
# PROJECT PATHS
# ---------------------------------------------------------------------

# backend/app/config.py -> backend/
BACKEND_DIR = Path(__file__).resolve().parents[1]

# backend/.env
ENV_FILE = BACKEND_DIR / ".env"


# ---------------------------------------------------------------------
# TYPE ALIASES
# ---------------------------------------------------------------------

Environment = Literal[
    "development",
    "testing",
    "staging",
    "production",
]

LogLevel = Literal[
    "DEBUG",
    "INFO",
    "WARNING",
    "ERROR",
    "CRITICAL",
]


# ---------------------------------------------------------------------
# SETTINGS
# ---------------------------------------------------------------------

class Settings(BaseSettings):
    """Validated settings shared across all SmartTrip backend modules."""

    model_config = SettingsConfigDict(
        env_file=ENV_FILE,
        env_file_encoding="utf-8",
        env_prefix="",
        case_sensitive=False,
        extra="ignore",
        validate_default=True,
        hide_input_in_errors=True,
    )

    # -----------------------------------------------------------------
    # APPLICATION METADATA
    # -----------------------------------------------------------------

    app_name: Annotated[
        str, Field(min_length=3, max_length=100)
    ] = "SmartTrip Ethiopia API"

    app_version: str = "1.0.0"

    app_environment: Environment = Field(
        default="development",
        validation_alias=AliasChoices("APP_ENVIRONMENT", "APP_ENV"),
    )

    debug: bool = False

    api_v1_prefix: str = "/api/v1"

    # -----------------------------------------------------------------
    # API DOCUMENTATION
    # -----------------------------------------------------------------

    docs_enabled: bool = True

    # -----------------------------------------------------------------
    # DATABASE — POSTGRESQL 18
    # -----------------------------------------------------------------

    database_url_override: SecretStr | None = Field(
        default=None,
        validation_alias="DATABASE_URL",
        description="Optional full PostgreSQL connection URL override.",
    )

    database_host: str = "localhost"

    database_port: Annotated[
        int, Field(ge=1, le=65535)
    ] = 5432

    database_name: Annotated[
        str, Field(min_length=1, max_length=63)
    ] = "SmartTrip Ethiopia"

    database_user: Annotated[
        str, Field(min_length=1, max_length=63)
    ] = "postgres"

    database_password: SecretStr = SecretStr("")

    database_ssl_mode: Literal[
        "disable",
        "allow",
        "prefer",
        "require",
        "verify-ca",
        "verify-full",
    ] = "prefer"

    # SQLAlchemy connection pool
    database_pool_size: Annotated[
        int, Field(ge=1, le=100)
    ] = 5

    database_max_overflow: Annotated[
        int, Field(ge=0, le=200)
    ] = 10

    database_pool_timeout: Annotated[
        int, Field(ge=1, le=300)
    ] = 30

    database_pool_recycle: Annotated[
        int, Field(ge=60, le=86400)
    ] = 1800

    database_pool_pre_ping: bool = True

    database_echo: bool = False

    # -----------------------------------------------------------------
    # AUTHENTICATION AND TOKEN POLICY
    # -----------------------------------------------------------------

    secret_key: SecretStr = SecretStr("dev-only-change-me-in-env-32-chars-min")

    jwt_algorithm: Literal["HS256"] = "HS256"

    access_token_expire_minutes: Annotated[
        int, Field(ge=5, le=1440)
    ] = 30

    refresh_token_expire_days: Annotated[
        int, Field(ge=1, le=90)
    ] = 7

    # -----------------------------------------------------------------
    # PAYMENT & ETHIOPIAN BANKS / WALLETS
    # -----------------------------------------------------------------

    payment_currency: str = "ETB"

    payment_default_timeout_seconds: Annotated[
        int, Field(ge=1, le=60)
    ] = 20

    payment_callback_url: str | None = None

    payment_webhook_url: str | None = None

    payment_return_url: str | None = None

    payment_gateway_enabled: bool = False

    payment_gateway_provider: str = "chapa"

    payment_gateway_api_base_url: str | None = None

    payment_gateway_public_key: str | None = None

    payment_gateway_secret_key: SecretStr = SecretStr("")

    payment_gateway_webhook_secret: SecretStr = SecretStr("")

    payment_gateway_timeout_seconds: Annotated[
        int, Field(ge=1, le=60)
    ] = 20

    eth_banks_enabled: bool = False

    eth_banks_supported: str = (
        "CBE,TELEBIRR,CBE_BIRR,AMOLE,DASHEN,AWASH,BOA,NIB,COOP,ZEMEN,WEGAGEN,HIBRET,BUNNA"
    )

    telebirr_enabled: bool = False

    telebirr_api_base_url: str | None = None

    telebirr_merchant_id: str | None = None

    telebirr_timeout_seconds: Annotated[
        int, Field(ge=1, le=60)
    ] = 20

    cbe_birr_enabled: bool = False

    cbe_birr_api_base_url: str | None = None

    cbe_birr_merchant_id: str | None = None

    cbe_birr_timeout_seconds: Annotated[
        int, Field(ge=1, le=60)
    ] = 20

    bank_transfer_enabled: bool = False

    bank_transfer_api_base_url: str | None = None

    bank_transfer_merchant_id: str | None = None

    bank_transfer_timeout_seconds: Annotated[
        int, Field(ge=1, le=60)
    ] = 20

    bank_transfer_default_bank: str = "CBE"

    amole_enabled: bool = False

    amole_api_base_url: str | None = None

    amole_merchant_id: str | None = None

    amole_timeout_seconds: Annotated[
        int, Field(ge=1, le=60)
    ] = 20

    # -----------------------------------------------------------------
    # CORS
    # -----------------------------------------------------------------

    cors_origins: list[str] = Field(
        default_factory=lambda: [
            "http://localhost:3000",
            "http://localhost:8080",
            "http://127.0.0.1:8080",
        ]
    )

    cors_allow_credentials: bool = True

    cors_allowed_methods: list[str] = Field(
        default_factory=lambda: [
            "GET",
            "POST",
            "PUT",
            "PATCH",
            "DELETE",
            "OPTIONS",
        ]
    )

    cors_allowed_headers: list[str] = Field(
        default_factory=lambda: [
            "Authorization",
            "Content-Type",
            "Accept",
            "Origin",
            "X-Request-ID",
        ]
    )

    # -----------------------------------------------------------------
    # REQUEST AND PAGINATION LIMITS
    # -----------------------------------------------------------------

    default_page_size: Annotated[
        int, Field(ge=1, le=100)
    ] = 20

    max_page_size: Annotated[
        int, Field(ge=1, le=200)
    ] = 100

    # -----------------------------------------------------------------
    # LOGGING
    # -----------------------------------------------------------------

    log_level: LogLevel = "INFO"

    log_json: bool = False

    # -----------------------------------------------------------------
    # VALIDATORS
    # -----------------------------------------------------------------

    @field_validator("database_name")
    @classmethod
    def validate_database_name(cls, value: str) -> str:
        """Trim surrounding whitespace while preserving internal spaces."""

        cleaned = value.strip()
        if not cleaned:
            raise ValueError("DATABASE_NAME cannot be empty.")
        return cleaned

    @field_validator("app_version")
    @classmethod
    def validate_app_version(cls, value: str) -> str:
        """Require a simple semantic-version format."""

        if not re.fullmatch(
            r"\d+\.\d+\.\d+(?:[-+][A-Za-z0-9.-]+)?",
            value,
        ):
            raise ValueError(
                "APP_VERSION must use a version such as 1.0.0."
            )

        return value

    @field_validator("api_v1_prefix")
    @classmethod
    def validate_api_prefix(cls, value: str) -> str:
        """Require an absolute API prefix without a trailing slash."""

        if not value.startswith("/"):
            raise ValueError("API_V1_PREFIX must start with '/'.")

        if value != "/" and value.endswith("/"):
            raise ValueError(
                "API_V1_PREFIX must not end with '/'."
            )

        if " " in value or "?" in value or "#" in value:
            raise ValueError("API_V1_PREFIX is invalid.")

        return value

    @field_validator("payment_currency")
    @classmethod
    def validate_payment_currency(cls, value: str) -> str:
        """Normalize three-letter payment currency code."""

        cleaned = value.strip().upper()
        if len(cleaned) != 3 or not cleaned.isalpha():
            raise ValueError("PAYMENT_CURRENCY must be a 3-letter ISO code.")
        return cleaned

    @field_validator("cors_origins")
    @classmethod
    def validate_cors_origins(
        cls,
        origins: list[str],
    ) -> list[str]:
        """Validate origin syntax and remove duplicates."""

        cleaned: list[str] = []

        for origin in origins:
            origin = origin.strip().rstrip("/")

            if origin == "*":
                raise ValueError(
                    "Wildcard CORS origins are not allowed. "
                    "Configure explicit trusted origins."
                )

            parsed = urlsplit(origin)

            if (
                parsed.scheme not in {"http", "https"}
                or not parsed.netloc
                or parsed.path
                or parsed.query
                or parsed.fragment
            ):
                raise ValueError(
                    f"Invalid CORS origin: {origin!r}"
                )

            if origin not in cleaned:
                cleaned.append(origin)

        return cleaned

    @field_validator("cors_allowed_methods")
    @classmethod
    def validate_cors_methods(
        cls,
        methods: list[str],
    ) -> list[str]:
        """Normalize allowed HTTP methods."""

        normalized = list(
            dict.fromkeys(method.strip().upper() for method in methods)
        )

        allowed = {
            "GET",
            "POST",
            "PUT",
            "PATCH",
            "DELETE",
            "OPTIONS",
            "HEAD",
        }

        if not normalized or any(
            method not in allowed for method in normalized
        ):
            raise ValueError(
                "CORS_ALLOWED_METHODS contains an unsupported method."
            )

        return normalized

    @model_validator(mode="after")
    def validate_configuration(self) -> "Settings":
        """Enforce related settings and production safeguards."""

        if self.default_page_size > self.max_page_size:
            raise ValueError(
                "DEFAULT_PAGE_SIZE cannot exceed MAX_PAGE_SIZE."
            )

        if self.database_echo and self.app_environment == "production":
            raise ValueError(
                "DATABASE_ECHO must be disabled in production."
            )

        if self.debug and self.app_environment == "production":
            raise ValueError(
                "DEBUG must be false in production."
            )

        if self.app_environment == "production":
            secret = self.secret_key.get_secret_value()

            if (
                len(secret) < 32
                or secret == "dev-only-change-me-in-env-32-chars-min"
            ):
                raise ValueError(
                    "Production SECRET_KEY must contain at least "
                    "32 characters of cryptographically random data."
                )

            if (
                not self.database_url_override
                and not self.database_password.get_secret_value()
            ):
                raise ValueError(
                    "DATABASE_PASSWORD or DATABASE_URL is required in production."
                )

            if self.database_ssl_mode not in {
                "require",
                "verify-ca",
                "verify-full",
            }:
                raise ValueError(
                    "Production database SSL mode must be "
                    "require, verify-ca, or verify-full."
                )

            if not self.cors_origins:
                raise ValueError(
                    "Production must configure trusted CORS origins."
                )

            if any(
                urlsplit(origin).scheme != "https"
                for origin in self.cors_origins
            ):
                raise ValueError(
                    "Production CORS origins must use HTTPS."
                )

            if self.docs_enabled:
                raise ValueError(
                    "Disable public API documentation in production "
                    "unless access is explicitly protected."
                )

        return self

    # -----------------------------------------------------------------
    # DERIVED PROPERTIES
    # -----------------------------------------------------------------

    @property
    def is_development(self) -> bool:
        return self.app_environment == "development"

    @property
    def is_testing(self) -> bool:
        return self.app_environment == "testing"

    @property
    def is_production(self) -> bool:
        return self.app_environment == "production"

    @property
    def database_url(self) -> URL:
        """
        Return a SQLAlchemy URL object targeting PostgreSQL 18.

        If DATABASE_URL is set in .env, parse and normalize it to use
        psycopg; otherwise build safely from individual DATABASE_* fields.
        """

        if self.database_url_override:
            raw_url = self.database_url_override.get_secret_value().strip()
            if raw_url.startswith("postgresql://"):
                raw_url = raw_url.replace(
                    "postgresql://", "postgresql+psycopg://", 1
                )
            return make_url(raw_url)

        return URL.create(
            drivername="postgresql+psycopg",
            username=self.database_user,
            password=self.database_password.get_secret_value(),
            host=self.database_host,
            port=self.database_port,
            database=self.database_name,
            query={"sslmode": self.database_ssl_mode},
        )

    @property
    def sqlalchemy_engine_options(self) -> dict[str, object]:
        """Options consumed by database.py when creating the SQLAlchemy engine."""

        return {
            "pool_pre_ping": self.database_pool_pre_ping,
            "pool_recycle": self.database_pool_recycle,
            "pool_timeout": self.database_pool_timeout,
            "pool_size": self.database_pool_size,
            "max_overflow": self.database_max_overflow,
            "echo": self.database_echo,
        }


# ---------------------------------------------------------------------
# SETTINGS FACTORY
# ---------------------------------------------------------------------

@lru_cache(maxsize=1)
def get_settings() -> Settings:
    """
    Return one cached, validated Settings instance.

    Tests can reset it via get_settings.cache_clear().
    """

    return Settings()


# ---------------------------------------------------------------------
# SHARED SETTINGS INSTANCE
# ---------------------------------------------------------------------

settings = get_settings()


# ---------------------------------------------------------------------
# LOGGING CONFIGURATION
# ---------------------------------------------------------------------

def configure_logging() -> None:
    """
    Configure application-wide logging safely.

    Never log database URLs, passwords, JWTs, or payment secrets.
    """

    logging.basicConfig(
        level=getattr(logging, settings.log_level),
        format="%(asctime)s | %(levelname)s | %(name)s | %(message)s",
        force=False,
    )