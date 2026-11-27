
"""
SmartTrip Ethiopia
==================
User Profile API

Responsibilities:
- Retrieve the authenticated user's profile.
- Update permitted profile fields.
- Protect privileged and sensitive account fields.
- Validate email and profile input.
- Prevent duplicate email addresses where supported.
- Handle database transactions safely.
- Return consistent API response structures.

Administrative user management belongs in a separate, role-protected
management API.
"""

from __future__ import annotations

import logging
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.encoders import jsonable_encoder
from pydantic import BaseModel, ConfigDict, EmailStr, Field
from sqlalchemy import inspect, select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import get_current_user
from app.models import User

logger = logging.getLogger(__name__)

router = APIRouter(
    prefix="/users",
    tags=["Users"],
)


# ---------------------------------------------------------------------
# API SCHEMAS
# ---------------------------------------------------------------------

class UserProfileUpdateRequest(BaseModel):
    """Only explicitly permitted profile fields can be submitted."""

    model_config = ConfigDict(extra="forbid")

    full_name: str | None = Field(
        default=None,
        min_length=2,
        max_length=150,
        description="The user's display name.",
    )
    email: EmailStr | None = Field(
        default=None,
        description="The user's email address.",
    )
    phone: str | None = Field(
        default=None,
        max_length=30,
        description="The user's contact number.",
    )


# ---------------------------------------------------------------------
# MODEL COMPATIBILITY AND SERIALIZATION
# ---------------------------------------------------------------------

PROFILE_FIELD_ALIASES: dict[str, tuple[str, ...]] = {
    "full_name": ("full_name", "name"),
    "email": ("email",),
    "phone": ("phone", "phone_number"),
}

PUBLIC_PROFILE_FIELDS = {
    "id",
    "full_name",
    "first_name",
    "last_name",
    "name",
    "email",
    "phone",
    "phone_number",
    "role",
    "status",
    "account_status",
    "created_at",
    "updated_at",
}


def _mapped_columns() -> set[str]:
    """Get mapped column names from the existing SQLAlchemy User model."""
    return {column.key for column in inspect(User).columns}


def _resolve_profile_field(public_name: str) -> str | None:
    """Resolve a public API field to a supported database model field."""
    available = _mapped_columns()

    for candidate in PROFILE_FIELD_ALIASES.get(public_name, ()):
        if candidate in available:
            return candidate

    return None


def _serialize_user(user: User) -> dict[str, Any]:
    """
    Serialize public profile attributes only.

    Password hashes, reset tokens, authentication secrets, and other
    unlisted model columns are never returned.
    """
    available = _mapped_columns()
    result: dict[str, Any] = {}

    for field in PUBLIC_PROFILE_FIELDS:
        if field not in available:
            continue

        value = getattr(user, field, None)

        if value is not None and hasattr(value, "value"):
            value = value.value

        result[field] = value

    # Support models that store a person's name in separate columns.
    if "full_name" not in result:
        first_name = result.get("first_name") or ""
        last_name = result.get("last_name") or ""
        combined_name = f"{first_name} {last_name}".strip()

        if combined_name:
            result["full_name"] = combined_name

    # Avoid returning multiple representations of the same phone number.
    if "phone" not in result and "phone_number" in result:
        result["phone"] = result["phone_number"]

    result.pop("phone_number", None)

    return jsonable_encoder(result)


def _not_found() -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_404_NOT_FOUND,
        detail="User profile not found.",
    )


# ---------------------------------------------------------------------
# AUTHENTICATED PROFILE ENDPOINTS
# ---------------------------------------------------------------------

@router.get(
    "/me",
    summary="Get my profile",
    description="Returns the authenticated user's public profile.",
    response_description="The user's profile.",
)
def get_my_profile(
    current_user: User = Depends(get_current_user),
) -> dict[str, Any]:
    """Return the profile of the authenticated account."""
    if current_user is None:
        raise _not_found()

    return {
        "success": True,
        "data": _serialize_user(current_user),
    }


@router.patch(
    "/me",
    summary="Update my profile",
    description=(
        "Updates permitted profile fields for the authenticated user. "
        "Roles, account status, and credentials cannot be changed here."
    ),
    response_description="The updated user profile.",
)
def update_my_profile(
    payload: UserProfileUpdateRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> dict[str, Any]:
    """Update the authenticated user's permitted profile attributes."""

    if current_user is None:
        raise _not_found()

    requested_changes = payload.model_dump(exclude_unset=True)

    if not requested_changes:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Provide at least one field to update.",
        )

    mapped_fields = _mapped_columns()
    resolved_changes: dict[str, Any] = {}

    # Resolve public API names against the actual existing model.
    for public_field, value in requested_changes.items():
        model_field = _resolve_profile_field(public_field)

        if model_field is None:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=(
                    f"The current user model does not support "
                    f"updating '{public_field}'."
                ),
            )

        resolved_changes[model_field] = value

    # Handle models that store full names as first/last name columns.
    if "full_name" in requested_changes:
        full_name_field = _resolve_profile_field("full_name")

        if full_name_field is None:
            if {"first_name", "last_name"}.issubset(mapped_fields):
                full_name = requested_changes["full_name"]

                if full_name is None:
                    raise HTTPException(
                        status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                        detail="A full name cannot be empty.",
                    )

                name_parts = full_name.strip().split(maxsplit=1)
                resolved_changes.pop("full_name", None)
                resolved_changes["first_name"] = name_parts[0]
                resolved_changes["last_name"] = (
                    name_parts[1] if len(name_parts) > 1 else ""
                )

    # Normalize the email address before checking for duplicates.
    email_field = _resolve_profile_field("email")

    if "email" in requested_changes and email_field:
        new_email = requested_changes["email"]

        if new_email is not None:
            normalized_email = str(new_email).strip().lower()
            resolved_changes[email_field] = normalized_email

            if hasattr(User, email_field):
                email_column = getattr(User, email_field)

                id_field = "id" if "id" in mapped_fields else None

                if id_field:
                    current_id = getattr(current_user, id_field)
                    duplicate_query = select(User).where(
                        email_column == normalized_email,
                        getattr(User, id_field) != current_id,
                    )
                else:
                    duplicate_query = select(User).where(
                        email_column == normalized_email,
                    )

                duplicate = db.execute(
                    duplicate_query.limit(1)
                ).scalar_one_or_none()

                if duplicate is not None:
                    raise HTTPException(
                        status_code=status.HTTP_409_CONFLICT,
                        detail="That email address is already in use.",
                    )

    # Never permit privileged fields through this endpoint.
    forbidden_fields = {
        "password",
        "password_hash",
        "hashed_password",
        "role",
        "status",
        "account_status",
        "is_admin",
        "is_superuser",
        "is_verified",
        "email_verified",
        "refresh_token",
        "reset_token",
    }

    if forbidden_fields.intersection(resolved_changes):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="One or more requested fields cannot be changed here.",
        )

    try:
        for field, value in resolved_changes.items():
            setattr(current_user, field, value)

        db.add(current_user)
        db.commit()
        db.refresh(current_user)

    except IntegrityError:
        db.rollback()
        logger.warning(
            "Profile update rejected by a database constraint."
        )
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                "The profile update conflicts with existing account data."
            ),
        ) from None

    except SQLAlchemyError:
        db.rollback()
        logger.exception("Database error while updating user profile.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="The profile could not be updated.",
        ) from None

    except Exception:
        db.rollback()
        logger.exception("Unexpected error while updating user profile.")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="An unexpected error occurred while updating the profile.",
        ) from None

    logger.info("Authenticated user profile updated successfully.")

    return {
        "success": True,
        "message": "Profile updated successfully.",
        "data": _serialize_user(current_user),
    }
