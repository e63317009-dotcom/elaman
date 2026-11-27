"""Audit log API endpoints and persistence service for SmartTrip Ethiopia.

Reads and writes immutable audit entries in `public.audit_logs`
(`id`, `actor_user_id`, `action`, `entity_type`, `entity_id`,
`ip_address`, `details`, `created_at`).
"""

from __future__ import annotations

import json
import logging
from datetime import datetime, timezone
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import transaction_scope
from app.dependencies import AdminOrSupport, CurrentAdmin, DatabaseSession

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/audit-logs",
    tags=["Audit Logs"],
)


# ===========================================================================
# Schemas
# ===========================================================================

class AuditLogEntryOut(BaseModel):
    """Serialized audit log record."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    actor_user_id: UUID | None = None
    action: str
    entity_type: str
    entity_id: str | None = None
    ip_address: str | None = None
    details: dict[str, Any] = Field(default_factory=dict)
    created_at: datetime

    @field_validator("details", mode="before")
    @classmethod
    def _coerce_details(cls, value: Any) -> dict[str, Any]:
        if value is None:
            return {}
        if isinstance(value, dict):
            return value
        if isinstance(value, str):
            raw = value.strip()
            if not raw:
                return {}
            try:
                parsed = json.loads(raw)
                return parsed if isinstance(parsed, dict) else {"value": parsed}
            except json.JSONDecodeError:
                return {"raw": raw}
        return {"value": value}


class AuditLogCreateIn(BaseModel):
    """Request payload for creating an audit log record."""

    actor_user_id: UUID | None = None
    action: str = Field(..., min_length=1, max_length=120)
    entity_type: str = Field(..., min_length=1, max_length=120)
    entity_id: str | None = Field(default=None, max_length=255)
    ip_address: str | None = Field(default=None, max_length=100)
    details: dict[str, Any] = Field(default_factory=dict)

    @field_validator("action")
    @classmethod
    def _normalize_action(cls, value: str) -> str:
        normalized = value.strip().upper()
        if not normalized:
            raise ValueError("action must not be empty.")
        return normalized

    @field_validator("entity_type")
    @classmethod
    def _normalize_entity_type(cls, value: str) -> str:
        normalized = value.strip().lower()
        if not normalized:
            raise ValueError("entity_type must not be empty.")
        return normalized

    @field_validator("entity_id", "ip_address", mode="before")
    @classmethod
    def _clean_optional_text(cls, value: Any) -> str | None:
        if value is None:
            return None
        cleaned = str(value).strip()
        return cleaned if cleaned else None


# ===========================================================================
# Helpers & Audit Persistence Service
# ===========================================================================

def _sanitize_ip(candidate: str | None) -> str | None:
    """Normalize IPv4/IPv6 strings for PostgreSQL `inet` columns."""
    if not candidate:
        return None
    val = candidate.strip()
    if not val:
        return None
    if "%" in val:
        val = val.split("%", 1)[0]
    if val.startswith("[") and "]" in val:
        val = val[1 : val.index("]")]
    elif val.count(":") == 1 and "." in val:
        host_part, port_part = val.rsplit(":", 1)
        if port_part.isdigit():
            val = host_part
    return val or None


def extract_client_ip(request: Request | None) -> str | None:
    """Extract client IP address from proxy headers or direct socket."""
    if request is None:
        return None

    forwarded_for = request.headers.get("x-forwarded-for")
    if forwarded_for:
        first_hop = forwarded_for.split(",")[0].strip()
        if first_hop:
            return _sanitize_ip(first_hop)

    real_ip = request.headers.get("x-real-ip")
    if real_ip and real_ip.strip():
        return _sanitize_ip(real_ip.strip())

    if request.client and request.client.host:
        return _sanitize_ip(request.client.host.strip())

    return None


def _normalize_uuid(user_id: UUID | str | None) -> str | None:
    if user_id is None:
        return None
    if isinstance(user_id, UUID):
        return str(user_id)
    raw = str(user_id).strip()
    if not raw:
        return None
    return str(UUID(raw))


def _serialize_details(details: dict[str, Any] | None) -> str:
    if not details:
        return "{}"
    return json.dumps(details, default=str, ensure_ascii=False)


def _insert_audit_log_row(
    db: Session,
    *,
    action: str,
    entity_type: str,
    entity_id: str | None = None,
    actor_user_id: UUID | str | None = None,
    ip_address: str | None = None,
    details: dict[str, Any] | None = None,
    created_at: datetime | None = None,
) -> int:
    clean_action = action.strip().upper()
    clean_entity_type = entity_type.strip().lower()
    clean_entity_id = (
        entity_id.strip() if isinstance(entity_id, str) and entity_id.strip() else None
    )
    clean_ip = _sanitize_ip(ip_address)
    clean_actor_id = _normalize_uuid(actor_user_id)
    ts = created_at if created_at is not None else datetime.now(timezone.utc)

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
        RETURNING id
        """
    )
    params = {
        "actor_user_id": clean_actor_id,
        "action": clean_action,
        "entity_type": clean_entity_type,
        "entity_id": clean_entity_id,
        "ip_address": clean_ip,
        "details": _serialize_details(details),
        "created_at": ts,
    }

    inserted_id = db.execute(sql, params).scalar_one()
    return int(inserted_id)


def record_audit_log(
    db: Session | None,
    *,
    action: str,
    entity_type: str,
    entity_id: str | None = None,
    actor_user_id: UUID | str | None = None,
    ip_address: str | None = None,
    details: dict[str, Any] | None = None,
    created_at: datetime | None = None,
) -> int:
    """Record an audit entry into `public.audit_logs`.

    When `db` is provided, executes within the caller's transaction so audit
    entries stay atomic with domain operations. When `db` is `None`, opens a
    dedicated `transaction_scope()` automatically.
    """
    try:
        if db is not None:
            return _insert_audit_log_row(
                db,
                action=action,
                entity_type=entity_type,
                entity_id=entity_id,
                actor_user_id=actor_user_id,
                ip_address=ip_address,
                details=details,
                created_at=created_at,
            )

        with transaction_scope() as scoped_db:
            return _insert_audit_log_row(
                scoped_db,
                action=action,
                entity_type=entity_type,
                entity_id=entity_id,
                actor_user_id=actor_user_id,
                ip_address=ip_address,
                details=details,
                created_at=created_at,
            )
    except SQLAlchemyError as exc:
        logger.exception(
            "Failed to record audit log action=%s entity_type=%s entity_id=%s",
            action,
            entity_type,
            entity_id,
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to persist audit log entry.",
        ) from exc


def _map_row(row: Any) -> AuditLogEntryOut:
    data = dict(row._mapping) if hasattr(row, "_mapping") else dict(row)
    return AuditLogEntryOut(
        id=int(data["id"]),
        actor_user_id=data.get("actor_user_id"),
        action=str(data.get("action") or "UNKNOWN_ACTION").upper(),
        entity_type=str(data.get("entity_type") or "system").lower(),
        entity_id=data.get("entity_id"),
        ip_address=data.get("ip_address"),
        details=data.get("details") or {},
        created_at=data["created_at"],
    )


# ===========================================================================
# Endpoints
# ===========================================================================

@router.get(
    "",
    response_model=list[AuditLogEntryOut],
    summary="List audit logs",
)
def list_audit_logs(
    db: DatabaseSession,
    _actor: AdminOrSupport,
    entity_type: str | None = Query(default=None, max_length=120),
    action: str | None = Query(default=None, max_length=120),
    actor_user_id: UUID | None = Query(default=None),
    search: str | None = Query(default=None, max_length=200),
    limit: int = Query(default=200, ge=1, le=500),
    offset: int = Query(default=0, ge=0),
) -> list[AuditLogEntryOut]:
    """Return audit logs from `public.audit_logs` ordered newest first."""
    clauses: list[str] = []
    params: dict[str, Any] = {
        "limit": limit,
        "offset": offset,
    }

    if entity_type and entity_type.strip().lower() not in {"", "all"}:
        clauses.append("lower(entity_type) = :entity_type")
        params["entity_type"] = entity_type.strip().lower()

    if action and action.strip():
        clauses.append("upper(action) = :action")
        params["action"] = action.strip().upper()

    if actor_user_id is not None:
        clauses.append("actor_user_id = CAST(:actor_user_id AS uuid)")
        params["actor_user_id"] = str(actor_user_id)

    if search and search.strip():
        clauses.append(
            """
            (
                lower(action) LIKE :search_pattern
                OR lower(entity_type) LIKE :search_pattern
                OR lower(COALESCE(entity_id, '')) LIKE :search_pattern
                OR lower(COALESCE(host(ip_address), '')) LIKE :search_pattern
                OR lower(COALESCE(details::text, '')) LIKE :search_pattern
            )
            """
        )
        params["search_pattern"] = f"%{search.strip().lower()}%"

    where_clause = f"WHERE {' AND '.join(clauses)}" if clauses else ""

    sql = text(
        f"""
        SELECT
            id,
            actor_user_id,
            action,
            entity_type,
            entity_id,
            host(ip_address) AS ip_address,
            details,
            created_at
        FROM public.audit_logs
        {where_clause}
        ORDER BY created_at DESC, id DESC
        LIMIT :limit OFFSET :offset
        """
    )

    try:
        rows = db.execute(sql, params).fetchall()
        return [_map_row(row) for row in rows]
    except SQLAlchemyError as exc:
        logger.exception("Failed to query public.audit_logs")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to retrieve audit logs.",
        ) from exc


@router.post(
    "",
    response_model=AuditLogEntryOut,
    status_code=status.HTTP_201_CREATED,
    summary="Create an audit log record",
)
def create_audit_log(
    payload: AuditLogCreateIn,
    request: Request,
    db: DatabaseSession,
    actor: CurrentAdmin,
) -> AuditLogEntryOut:
    """Create a new audit log entry in `public.audit_logs`."""
    resolved_ip = payload.ip_address or extract_client_ip(request)
    resolved_actor_id = payload.actor_user_id or getattr(actor, "id", None)

    try:
        inserted_id = _insert_audit_log_row(
            db,
            action=payload.action,
            entity_type=payload.entity_type,
            entity_id=payload.entity_id,
            actor_user_id=resolved_actor_id,
            ip_address=resolved_ip,
            details=payload.details,
        )
        db.commit()

        row = db.execute(
            text(
                """
                SELECT
                    id,
                    actor_user_id,
                    action,
                    entity_type,
                    entity_id,
                    host(ip_address) AS ip_address,
                    details,
                    created_at
                FROM public.audit_logs
                WHERE id = :log_id
                """
            ),
            {"log_id": inserted_id},
        ).fetchone()
    except SQLAlchemyError as exc:
        db.rollback()
        logger.exception("Failed to create audit log entry")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to create audit log entry.",
        ) from exc

    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Created audit log entry not found.",
        )

    return _map_row(row)