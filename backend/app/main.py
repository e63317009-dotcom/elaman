"""
SmartTrip Ethiopia — Production-Oriented FastAPI Application
================================================================

File:
    backend/app/main.py

Responsibilities:
- Application creation and lifecycle management
- Central API router registration
- Versioned API endpoints and legacy route compatibility
- Environment-driven CORS configuration
- Structured application logging
- Request correlation IDs and automatic routine activity audit logging
- Consistent HTTP and validation error responses
- Liveness and readiness endpoints
- OpenAPI documentation
"""

from __future__ import annotations

import json
import logging
import os
import re
import time
import uuid
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from typing import Any
from urllib.parse import urlparse

from fastapi import (
    FastAPI,
    HTTPException,
    Request,
    Response,
)
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import text


# ===========================================================================
# Logging
# ===========================================================================

LOG_LEVEL = os.getenv("LOG_LEVEL", "INFO").upper()

if LOG_LEVEL not in {
    "DEBUG",
    "INFO",
    "WARNING",
    "ERROR",
    "CRITICAL",
}:
    LOG_LEVEL = "INFO"

logging.basicConfig(
    level=getattr(logging, LOG_LEVEL),
    format=(
        "%(asctime)s | %(levelname)s | %(name)s | "
        "%(message)s"
    ),
)

logger = logging.getLogger("smarttrip.api")


# ===========================================================================
# Environment configuration
# ===========================================================================

APP_NAME = "SmartTrip Ethiopia API"
APP_VERSION = "1.0.0"
APP_ENV = os.getenv("APP_ENV", "development").strip().lower()

API_V1_PREFIX = os.getenv(
    "API_V1_PREFIX",
    "/api/v1",
).strip().rstrip("/")

if not API_V1_PREFIX.startswith("/"):
    API_V1_PREFIX = f"/{API_V1_PREFIX}"

if API_V1_PREFIX == "":
    API_V1_PREFIX = "/api/v1"

ENABLE_LEGACY_ROUTES = (
    os.getenv("ENABLE_LEGACY_ROUTES", "true").strip().lower()
    in {"1", "true", "yes", "on"}
)

DOCS_ENABLED = (
    os.getenv("API_DOCS_ENABLED", "true").strip().lower()
    in {"1", "true", "yes", "on"}
)

if APP_ENV == "production" and DOCS_ENABLED:
    logger.warning(
        "API documentation is enabled in production. "
        "Disable it if public documentation is not intended."
    )


# ===========================================================================
# CORS configuration
# ===========================================================================

DEFAULT_CORS_ORIGINS = [
    "http://localhost",
    "http://localhost:3000",
    "http://localhost:5173",
    "http://127.0.0.1:8000",
    "http://10.0.2.2",
]


def _get_cors_origins() -> list[str]:
    """Read allowed browser origins from the environment."""
    raw_origins = os.getenv(
        "SMARTTRIP_CORS_ORIGINS",
        "",
    ).strip()

    if not raw_origins:
        if APP_ENV == "production":
            logger.warning(
                "No production CORS origins configured. "
                "Cross-origin browser requests will not be allowed."
            )
            return []

        return DEFAULT_CORS_ORIGINS

    origins: list[str] = []

    for item in raw_origins.split(","):
        origin = item.strip()

        if not origin:
            continue

        parsed = urlparse(origin)

        if (
            parsed.scheme not in {"http", "https"}
            or not parsed.netloc
            or parsed.path not in {"", "/"}
            or parsed.params
            or parsed.query
            or parsed.fragment
            or "*" in origin
        ):
            raise RuntimeError(
                "Invalid SMARTTRIP_CORS_ORIGINS entry. "
                "Provide exact origins such as https://example.com."
            )

        if origin not in origins:
            origins.append(origin)

    return origins


# ===========================================================================
# API router imports
# ===========================================================================

from app.api import (  # noqa: E402
    auth,
    audit_logs,
    bookings,
    management,
    notifications,
    payments,
    tickets,
    transport,
    trips,
    users,
)


API_ROUTERS = (
    auth.router,
    users.router,
    transport.router,
    trips.router,
    bookings.router,
    payments.router,
    tickets.router,
    notifications.router,
    management.router,
    audit_logs.router,
)


# ===========================================================================
# Routine activity audit helper
# ===========================================================================

_IGNORED_AUDIT_PATHS = {
    "/",
    "/health",
    "/health/live",
    "/health/ready",
    "/docs",
    "/redoc",
    "/openapi.json",
}


def _should_record_routine_audit(request: Request) -> bool:
    if request.method.upper() == "OPTIONS":
        return False
    path = request.url.path.rstrip("/") or "/"
    if path in _IGNORED_AUDIT_PATHS:
        return False
    if path.endswith("/audit-logs") and request.method.upper() == "GET":
        return False
    return True


def _infer_entity_and_action(method: str, path: str, status_code: int) -> tuple[str, str]:
    clean_path = path.lower()
    if clean_path.startswith(API_V1_PREFIX.lower()):
        clean_path = clean_path[len(API_V1_PREFIX) :] or "/"

    segments = [seg for seg in clean_path.split("/") if seg]
    resource = segments[0] if segments else "system"

    entity_map = {
        "auth": "auth",
        "login": "auth",
        "register": "auth",
        "users": "user",
        "trips": "trip",
        "transport": "trip",
        "bookings": "booking",
        "seats": "booking",
        "payments": "payment",
        "tickets": "ticket",
        "notifications": "notification",
        "management": "management",
        "audit-logs": "audit_log",
    }
    entity_type = entity_map.get(resource, resource)

    verb_map = {
        "GET": "READ",
        "POST": "CREATE",
        "PUT": "UPDATE",
        "PATCH": "UPDATE",
        "DELETE": "DELETE",
    }
    verb = verb_map.get(method.upper(), method.upper())
    outcome = "FAILED" if status_code >= 400 else "SUCCESS"
    action = f"{entity_type.upper()}_{verb}_{outcome}"
    return entity_type, action


def _extract_client_ip(request: Request) -> str | None:
    forwarded = request.headers.get("X-Forwarded-For", "").strip()
    if forwarded:
        return forwarded.split(",")[0].strip()
    if request.client and request.client.host:
        return request.client.host.strip()
    return None


def _extract_valid_ip(request: Request) -> str | None:
    raw_ip = _extract_client_ip(request)
    if not raw_ip:
        return None
    cleaned = raw_ip.strip()
    if cleaned in {"testclient", "localhost", "unknown"}:
        return "127.0.0.1"
    return cleaned


def _extract_actor_uuid(request: Request) -> str | None:
    for attr in ("current_user", "user"):
        obj = getattr(request.state, attr, None)
        if isinstance(obj, dict):
            raw_id = obj.get("id") or obj.get("user_id")
            if raw_id:
                text_id = str(raw_id).strip()
                try:
                    return str(uuid.UUID(text_id))
                except ValueError:
                    pass
        elif obj is not None:
            for key in ("id", "user_id"):
                raw_id = getattr(obj, key, None)
                if raw_id:
                    text_id = str(raw_id).strip()
                    try:
                        return str(uuid.UUID(text_id))
                    except ValueError:
                        pass
    return None


def _extract_actor_hint(request: Request) -> str:
    for attr in ("current_user", "user"):
        obj = getattr(request.state, attr, None)
        if isinstance(obj, dict):
            for key in ("email", "username", "name", "id"):
                if obj.get(key):
                    return str(obj[key])
        elif obj is not None:
            for key in ("email", "username", "name", "id"):
                val = getattr(obj, key, None)
                if val:
                    return str(val)

    auth_header = request.headers.get("Authorization", "").strip()
    if auth_header.lower().startswith("bearer "):
        return "authenticated_user"
    return "anonymous"


def _write_routine_audit_log(
    *,
    request: Request,
    request_id: str,
    status_code: int,
    duration_ms: float,
) -> None:
    """Persist routine day-to-day API activity into public.audit_logs."""
    try:
        from app.database import engine

        entity_type, action = _infer_entity_and_action(
            request.method,
            request.url.path,
            status_code,
        )
        action = action[:100]
        entity_type = entity_type[:100]
        ip_address = _extract_valid_ip(request)
        actor_label = _extract_actor_hint(request)
        actor_user_id = _extract_actor_uuid(request)
        now_utc = datetime.now(timezone.utc)

        path_parts = [p for p in request.url.path.strip("/").split("/") if p]
        entity_id = path_parts[-1][:200] if len(path_parts) >= 2 else None

        payload_details = {
            "method": request.method.upper(),
            "path": request.url.path,
            "status_code": status_code,
            "duration_ms": round(duration_ms, 2),
            "request_id": request_id,
            "actor_label": actor_label,
            "ip_address": ip_address,
        }

        sql = text(
            """
            INSERT INTO public.audit_logs (
                actor_user_id,
                action,
                entity_type,
                entity_id,
                ip_address,
                details,
                created_at
            )
            VALUES (
                CAST(:actor_user_id AS uuid),
                :action,
                :entity_type,
                :entity_id,
                CAST(:ip_address AS inet),
                CAST(:details AS jsonb),
                :created_at
            )
            """
        )

        with engine.begin() as connection:
            connection.execute(
                sql,
                {
                    "actor_user_id": actor_user_id,
                    "action": action,
                    "entity_type": entity_type,
                    "entity_id": entity_id,
                    "ip_address": ip_address,
                    "details": json.dumps(payload_details),
                    "created_at": now_utc,
                },
            )
    except Exception:
        logger.debug("Routine audit log write skipped", exc_info=True)


# ===========================================================================
# Application lifecycle
# ===========================================================================

@asynccontextmanager
async def lifespan(application: FastAPI):
    """Manage startup and shutdown."""
    logger.info(
        "Starting %s version=%s environment=%s",
        APP_NAME,
        APP_VERSION,
        APP_ENV,
    )

    try:
        yield
    finally:
        logger.info("Shutting down %s", APP_NAME)


# ===========================================================================
# FastAPI application factory
# ===========================================================================

def create_application() -> FastAPI:
    """Build and configure the SmartTrip FastAPI application."""

    documentation_enabled = DOCS_ENABLED

    application = FastAPI(
        title=APP_NAME,
        description=(
            "SmartTrip Ethiopia backend for transport information, "
            "trip search, seat booking, electronic payment records, "
            "electronic tickets, notifications, and administration."
        ),
        version=APP_VERSION,
        docs_url="/docs" if documentation_enabled else None,
        redoc_url="/redoc" if documentation_enabled else None,
        openapi_url=(
            "/openapi.json" if documentation_enabled else None
        ),
        lifespan=lifespan,
        debug=APP_ENV != "production",
    )

    application.add_middleware(
        CORSMiddleware,
        allow_origins=_get_cors_origins(),
        allow_credentials=True,
        allow_methods=[
            "GET",
            "POST",
            "PUT",
            "PATCH",
            "DELETE",
            "OPTIONS",
        ],
        allow_headers=[
            "Authorization",
            "Content-Type",
            "Accept",
            "Origin",
            "X-Requested-With",
            "Idempotency-Key",
            "X-Request-ID",
        ],
        expose_headers=[
            "X-Request-ID",
        ],
        max_age=600,
    )

    @application.middleware("http")
    async def request_context_middleware(
        request: Request,
        call_next,
    ) -> Response:
        """Attach a request ID, time the request, and record routine activity."""
        supplied_id = request.headers.get("X-Request-ID", "").strip()

        if (
            supplied_id
            and len(supplied_id) <= 64
            and re.fullmatch(r"[A-Za-z0-9._-]+", supplied_id)
        ):
            request_id = supplied_id
        else:
            request_id = uuid.uuid4().hex

        request.state.request_id = request_id
        started_at = time.perf_counter()

        try:
            response = await call_next(request)
        except Exception:
            elapsed_ms = (time.perf_counter() - started_at) * 1000
            if _should_record_routine_audit(request):
                _write_routine_audit_log(
                    request=request,
                    request_id=request_id,
                    status_code=500,
                    duration_ms=elapsed_ms,
                )
            logger.exception(
                "Unhandled request exception request_id=%s "
                "method=%s path=%s duration_ms=%.2f",
                request_id,
                request.method,
                request.url.path,
                elapsed_ms,
            )
            raise

        elapsed_ms = (time.perf_counter() - started_at) * 1000
        response.headers["X-Request-ID"] = request_id

        if _should_record_routine_audit(request):
            _write_routine_audit_log(
                request=request,
                request_id=request_id,
                status_code=response.status_code,
                duration_ms=elapsed_ms,
            )

        logger.info(
            "HTTP request request_id=%s method=%s path=%s "
            "status=%s duration_ms=%.2f",
            request_id,
            request.method,
            request.url.path,
            response.status_code,
            elapsed_ms,
        )

        return response

    @application.exception_handler(HTTPException)
    async def http_exception_handler(
        request: Request,
        exc: HTTPException,
    ) -> JSONResponse:
        request_id = getattr(request.state, "request_id", None)
        headers = dict(exc.headers or {})

        return JSONResponse(
            status_code=exc.status_code,
            headers=headers,
            content={
                "error": {
                    "code": "HTTP_ERROR",
                    "message": (
                        exc.detail
                        if isinstance(exc.detail, str)
                        else "The request could not be completed."
                    ),
                },
                "request_id": request_id,
            },
        )

    @application.exception_handler(RequestValidationError)
    async def validation_exception_handler(
        request: Request,
        exc: RequestValidationError,
    ) -> JSONResponse:
        request_id = getattr(request.state, "request_id", None)
        errors = []

        for error in exc.errors():
            errors.append(
                {
                    "field": ".".join(str(part) for part in error.get("loc", ())),
                    "message": error.get("msg", "Invalid value."),
                    "type": error.get("type", "validation_error"),
                }
            )

        return JSONResponse(
            status_code=422,
            content={
                "error": {
                    "code": "VALIDATION_ERROR",
                    "message": "Request validation failed.",
                    "details": jsonable_encoder(errors),
                },
                "request_id": request_id,
            },
        )

    @application.exception_handler(Exception)
    async def unexpected_exception_handler(
        request: Request,
        exc: Exception,
    ) -> JSONResponse:
        request_id = getattr(request.state, "request_id", None)

        logger.error(
            "Unhandled application error request_id=%s path=%s",
            request_id,
            request.url.path,
            exc_info=(type(exc), exc, exc.__traceback__),
        )

        return JSONResponse(
            status_code=500,
            content={
                "error": {
                    "code": "INTERNAL_SERVER_ERROR",
                    "message": (
                        "An unexpected error occurred. "
                        "Use the request ID when contacting support."
                    ),
                },
                "request_id": request_id,
            },
        )

    for api_router in API_ROUTERS:
        application.include_router(
            api_router,
            prefix=API_V1_PREFIX,
        )

        if ENABLE_LEGACY_ROUTES:
            application.include_router(api_router)

    @application.get(
        "/",
        tags=["System"],
        summary="API information",
    )
    async def root() -> dict[str, Any]:
        return {
            "application": APP_NAME,
            "version": APP_VERSION,
            "environment": APP_ENV,
            "status": "running",
            "documentation": "/docs" if documentation_enabled else None,
            "health": "/health/live",
            "readiness": "/health/ready",
            "api_prefix": API_V1_PREFIX,
        }

    @application.get(
        "/health",
        tags=["System"],
        summary="Compatibility health endpoint",
    )
    async def health() -> dict[str, str]:
        return {
            "status": "healthy",
            "application": "SmartTrip Ethiopia",
        }

    @application.get(
        "/health/live",
        tags=["System"],
        summary="Liveness probe",
    )
    async def liveness() -> dict[str, str]:
        return {
            "status": "alive",
        }

    @application.get(
        "/health/ready",
        tags=["System"],
        summary="Readiness probe",
    )
    async def readiness() -> JSONResponse:
        try:
            from app.database import engine

            with engine.connect() as connection:
                connection.execute(text("SELECT 1"))

            return JSONResponse(
                status_code=200,
                content={
                    "status": "ready",
                    "checks": {
                        "database": "available",
                    },
                },
            )

        except Exception:
            logger.exception("Readiness check failed")

            return JSONResponse(
                status_code=503,
                content={
                    "status": "not_ready",
                    "checks": {
                        "database": "unavailable",
                    },
                },
            )

    return application


app = create_application()