"""
SmartTrip Ethiopia
File: backend/app/schemas.py

Purpose:
    Pydantic v2 request and response schemas for the SmartTrip Ethiopia FastAPI REST API.

Compatibility:
    Python 3.13+
    Pydantic v2
    SQLAlchemy 2.x

Important:
    This file validates API data at the transport boundary. It does not create,
    alter, or manage database tables or migrations.
"""

from __future__ import annotations

from datetime import datetime
from decimal import Decimal
from enum import Enum
import re
from typing import Any, Generic, TypeVar
from uuid import UUID

from pydantic import (
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    StringConstraints,
    field_validator,
    model_validator,
)
from typing_extensions import Annotated

ItemT = TypeVar("ItemT")

NonEmptyStr = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1)]
PhoneStr = Annotated[str, StringConstraints(strip_whitespace=True, min_length=7, max_length=30)]
CurrencyCodeStr = Annotated[
    str,
    StringConstraints(strip_whitespace=True, to_upper=True, pattern=r"^[A-Z]{3}$"),
]
IdempotencyKeyStr = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=8, max_length=255),
]
BankCodeStr = Annotated[
    str,
    StringConstraints(strip_whitespace=True, to_upper=True, min_length=2, max_length=32),
]

_ETHIOPIAN_PHONE_RE = re.compile(r"^(?:\+251|0)?(?:9|7)\d{8}$")


# ============================================================
# 1. SHARED BASE SCHEMAS
# ============================================================

class APIModel(BaseModel):
    """Strict base schema for SmartTrip API request and response payloads."""

    model_config = ConfigDict(
        from_attributes=True,
        extra="forbid",
        str_strip_whitespace=True,
        use_enum_values=True,
    )


class MessageResponse(APIModel):
    message: str = Field(min_length=1, max_length=500)


class ErrorResponse(APIModel):
    detail: str = Field(min_length=1, max_length=1000)


class PaginationParams(APIModel):
    page: int = Field(default=1, ge=1, le=100_000)
    page_size: int = Field(default=20, ge=1, le=100)


class PaginatedResponse(APIModel, Generic[ItemT]):
    items: list[ItemT]
    total: int = Field(ge=0)
    page: int = Field(ge=1)
    page_size: int = Field(ge=1)
    pages: int = Field(ge=0)


# ============================================================
# 2. ENUMS
# Values must match existing PostgreSQL enum labels.
# ============================================================

class UserRole(str, Enum):
    PASSENGER = "passenger"
    OPERATOR = "operator"
    ADMIN = "admin"
    DRIVER = "driver"
    SUPPORT = "support"


class AccountStatus(str, Enum):
    ACTIVE = "active"
    PENDING = "pending"
    SUSPENDED = "suspended"
    DEACTIVATED = "deactivated"


class VehicleStatus(str, Enum):
    ACTIVE = "active"
    MAINTENANCE = "maintenance"
    INACTIVE = "inactive"


class TripStatus(str, Enum):
    SCHEDULED = "scheduled"
    BOARDING = "boarding"
    DEPARTED = "departed"
    COMPLETED = "completed"
    CANCELLED = "cancelled"
    DELAYED = "delayed"


class SeatStatus(str, Enum):
    AVAILABLE = "available"
    RESERVED = "reserved"
    BOOKED = "booked"
    UNAVAILABLE = "unavailable"


class BookingStatus(str, Enum):
    PENDING_PAYMENT = "pending_payment"
    CONFIRMED = "confirmed"
    CANCELLED = "cancelled"
    EXPIRED = "expired"
    COMPLETED = "completed"


class PaymentMethod(str, Enum):
    TELEBIRR = "telebirr"
    CBE_BIRR = "cbe_birr"
    BANK_CARD = "bank_card"
    AMOLE = "amole"
    BANK_TRANSFER = "bank_transfer"
    OTHER = "other"


class PaymentStatus(str, Enum):
    PENDING = "pending"
    PROCESSING = "processing"
    SUCCESSFUL = "successful"
    FAILED = "failed"
    CANCELLED = "cancelled"
    REFUNDED = "refunded"
    PARTIALLY_REFUNDED = "partially_refunded"


class TicketStatus(str, Enum):
    VALID = "valid"
    USED = "used"
    CANCELLED = "cancelled"
    EXPIRED = "expired"


class NotificationStatus(str, Enum):
    UNREAD = "unread"
    READ = "read"
    ARCHIVED = "archived"


# ============================================================
# 3. AUTHENTICATION AND USERS
# ============================================================

class UserRegisterRequest(APIModel):
    full_name: Annotated[str, StringConstraints(min_length=2, max_length=150)]
    email: EmailStr | None = None
    phone: PhoneStr
    password: Annotated[str, StringConstraints(min_length=8, max_length=128)]
    preferred_language: Annotated[str, StringConstraints(min_length=2, max_length=10)] = "en"
    role: UserRole = UserRole.PASSENGER

    @model_validator(mode="after")
    def require_email_or_phone(self) -> UserRegisterRequest:
        if not self.email and not self.phone:
            raise ValueError("Provide an email address or phone number.")
        return self


class UserLoginRequest(APIModel):
    identifier: Annotated[str, StringConstraints(min_length=3, max_length=255)]
    password: Annotated[str, StringConstraints(min_length=1, max_length=128)]


class RefreshTokenRequest(APIModel):
    refresh_token: Annotated[str, StringConstraints(min_length=20, max_length=4096)]


class LogoutRequest(APIModel):
    refresh_token: str | None = Field(default=None, max_length=4096)


class PasswordChangeRequest(APIModel):
    current_password: Annotated[str, StringConstraints(min_length=1, max_length=128)]
    new_password: Annotated[str, StringConstraints(min_length=8, max_length=128)]

    @model_validator(mode="after")
    def passwords_must_differ(self) -> PasswordChangeRequest:
        if self.current_password == self.new_password:
            raise ValueError("The new password must differ from the current password.")
        return self


class PasswordResetRequest(APIModel):
    identifier: Annotated[str, StringConstraints(min_length=3, max_length=255)]


class PasswordResetConfirmRequest(APIModel):
    reset_token: Annotated[str, StringConstraints(min_length=10, max_length=4096)]
    new_password: Annotated[str, StringConstraints(min_length=8, max_length=128)]


class UserProfileUpdateRequest(APIModel):
    full_name: Annotated[str, StringConstraints(min_length=2, max_length=150)] | None = None
    email: EmailStr | None = None
    phone: PhoneStr | None = None
    preferred_language: Annotated[str, StringConstraints(min_length=2, max_length=10)] | None = None
    profile_image_url: str | None = Field(default=None, max_length=2048)

    @field_validator("profile_image_url")
    @classmethod
    def validate_profile_image_url(cls, value: str | None) -> str | None:
        if value is not None and not value.startswith(("https://", "http://")):
            raise ValueError("Profile image URL must use HTTP or HTTPS.")
        return value


class UserResponse(APIModel):
    id: UUID
    full_name: str
    email: EmailStr | None = None
    phone: str
    role: UserRole
    status: AccountStatus
    email_verified_at: datetime | None = None
    phone_verified_at: datetime | None = None
    profile_image_url: str | None = None
    preferred_language: str
    last_login_at: datetime | None = None
    created_at: datetime
    updated_at: datetime


class TokenResponse(APIModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int = Field(gt=0)
    user: UserResponse


class VerificationRequest(APIModel):
    code: Annotated[str, StringConstraints(min_length=4, max_length=12)]


# ============================================================
# 4. TRANSPORT COMPANIES
# ============================================================

class TransportCompanyCreateRequest(APIModel):
    company_name: Annotated[str, StringConstraints(min_length=2, max_length=180)]
    registration_number: str | None = Field(default=None, max_length=100)
    contact_phone: PhoneStr
    contact_email: EmailStr | None = None
    address: str | None = Field(default=None, max_length=2000)
    logo_url: str | None = Field(default=None, max_length=2048)
    description: str | None = Field(default=None, max_length=5000)


class TransportCompanyUpdateRequest(APIModel):
    company_name: Annotated[str, StringConstraints(min_length=2, max_length=180)] | None = None
    registration_number: str | None = Field(default=None, max_length=100)
    contact_phone: PhoneStr | None = None
    contact_email: EmailStr | None = None
    address: str | None = Field(default=None, max_length=2000)
    logo_url: str | None = Field(default=None, max_length=2048)
    description: str | None = Field(default=None, max_length=5000)
    is_verified: bool | None = None
    is_active: bool | None = None


class TransportCompanyResponse(APIModel):
    id: UUID
    company_name: str
    registration_number: str | None = None
    contact_phone: str
    contact_email: EmailStr | None = None
    address: str | None = None
    logo_url: str | None = None
    description: str | None = None
    is_verified: bool
    is_active: bool
    created_at: datetime
    updated_at: datetime


class CompanyMemberCreateRequest(APIModel):
    user_id: UUID
    member_role: Annotated[str, StringConstraints(min_length=2, max_length=30)]
    is_active: bool = True


class CompanyMemberResponse(APIModel):
    id: UUID
    company_id: UUID
    user_id: UUID
    member_role: str
    is_active: bool
    created_at: datetime


# ============================================================
# 5. VEHICLES
# ============================================================

class VehicleCreateRequest(APIModel):
    company_id: UUID
    registration_plate: Annotated[str, StringConstraints(min_length=2, max_length=40)]
    fleet_number: str | None = Field(default=None, max_length=50)
    make: str | None = Field(default=None, max_length=100)
    model: str | None = Field(default=None, max_length=100)
    manufacture_year: int | None = Field(default=None, ge=1900, le=2100)
    vehicle_type: Annotated[str, StringConstraints(min_length=2, max_length=50)]
    seat_capacity: int = Field(ge=1, le=200)
    status: VehicleStatus = VehicleStatus.ACTIVE
    amenities: dict[str, Any] = Field(default_factory=dict)


class VehicleUpdateRequest(APIModel):
    registration_plate: Annotated[str, StringConstraints(min_length=2, max_length=40)] | None = None
    fleet_number: str | None = Field(default=None, max_length=50)
    make: str | None = Field(default=None, max_length=100)
    model: str | None = Field(default=None, max_length=100)
    manufacture_year: int | None = Field(default=None, ge=1900, le=2100)
    vehicle_type: Annotated[str, StringConstraints(min_length=2, max_length=50)] | None = None
    seat_capacity: int | None = Field(default=None, ge=1, le=200)
    status: VehicleStatus | None = None
    amenities: dict[str, Any] | None = None


class VehicleResponse(APIModel):
    id: UUID
    company_id: UUID
    registration_plate: str
    fleet_number: str | None = None
    make: str | None = None
    model: str | None = None
    manufacture_year: int | None = None
    vehicle_type: str
    seat_capacity: int
    status: VehicleStatus
    amenities: dict[str, Any]
    created_at: datetime
    updated_at: datetime


# ============================================================
# 6. STOPS AND GEOGRAPHIC COORDINATES
# ============================================================

class Coordinates(APIModel):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)


class StopCreateRequest(APIModel):
    stop_name: Annotated[str, StringConstraints(min_length=2, max_length=180)]
    city: Annotated[str, StringConstraints(min_length=2, max_length=120)]
    region: str | None = Field(default=None, max_length=120)
    address: str | None = Field(default=None, max_length=2000)
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    is_active: bool = True


class StopUpdateRequest(APIModel):
    stop_name: Annotated[str, StringConstraints(min_length=2, max_length=180)] | None = None
    city: Annotated[str, StringConstraints(min_length=2, max_length=120)] | None = None
    region: str | None = Field(default=None, max_length=120)
    address: str | None = Field(default=None, max_length=2000)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    is_active: bool | None = None


class StopResponse(APIModel):
    id: UUID
    stop_name: str
    city: str
    region: str | None = None
    address: str | None = None
    latitude: float | None = None
    longitude: float | None = None
    is_active: bool
    created_at: datetime
    updated_at: datetime


# ============================================================
# 7. ROUTES AND ROUTE STOPS
# ============================================================

class RouteStopCreateRequest(APIModel):
    stop_id: UUID
    stop_order: int = Field(ge=1)
    distance_from_origin_km: Decimal | None = Field(default=None, ge=0, max_digits=9, decimal_places=2)
    arrival_offset_minutes: int | None = Field(default=None, ge=0)
    departure_offset_minutes: int | None = Field(default=None, ge=0)


class RouteStopResponse(APIModel):
    id: UUID
    route_id: UUID
    stop_id: UUID
    stop_order: int
    distance_from_origin_km: Decimal | None = None
    arrival_offset_minutes: int | None = None
    departure_offset_minutes: int | None = None


class RouteCreateRequest(APIModel):
    company_id: UUID
    route_name: Annotated[str, StringConstraints(min_length=2, max_length=180)]
    origin_stop_id: UUID
    destination_stop_id: UUID
    distance_km: Decimal | None = Field(default=None, gt=0, max_digits=9, decimal_places=2)
    estimated_duration_minutes: int | None = Field(default=None, gt=0)
    description: str | None = Field(default=None, max_length=5000)
    is_active: bool = True
    route_stops: list[RouteStopCreateRequest] = Field(default_factory=list, max_length=100)

    @model_validator(mode="after")
    def validate_route_endpoints(self) -> RouteCreateRequest:
        if self.origin_stop_id == self.destination_stop_id:
            raise ValueError("Origin and destination stops must be different.")

        if self.route_stops:
            orders = [stop.stop_order for stop in self.route_stops]
            if len(orders) != len(set(orders)):
                raise ValueError("Route stop order values must be unique.")

        return self


class RouteUpdateRequest(APIModel):
    route_name: Annotated[str, StringConstraints(min_length=2, max_length=180)] | None = None
    origin_stop_id: UUID | None = None
    destination_stop_id: UUID | None = None
    distance_km: Decimal | None = Field(default=None, gt=0, max_digits=9, decimal_places=2)
    estimated_duration_minutes: int | None = Field(default=None, gt=0)
    description: str | None = Field(default=None, max_length=5000)
    is_active: bool | None = None


class RouteResponse(APIModel):
    id: UUID
    company_id: UUID
    route_name: str
    origin_stop_id: UUID
    destination_stop_id: UUID
    distance_km: Decimal | None = None
    estimated_duration_minutes: int | None = None
    description: str | None = None
    is_active: bool
    created_at: datetime
    updated_at: datetime


class RouteDetailsResponse(RouteResponse):
    origin_stop: StopResponse | None = None
    destination_stop: StopResponse | None = None
    route_stops: list[RouteStopResponse] = Field(default_factory=list)


# ============================================================
# 8. TRIPS AND SCHEDULES
# ============================================================

class TripCreateRequest(APIModel):
    route_id: UUID
    vehicle_id: UUID
    driver_id: UUID | None = None
    departure_stop_id: UUID
    arrival_stop_id: UUID
    departure_at: datetime
    scheduled_arrival_at: datetime
    fare: Decimal = Field(ge=0, max_digits=12, decimal_places=2)
    currency: CurrencyCodeStr = "ETB"
    status: TripStatus = TripStatus.SCHEDULED
    available_seats: int | None = Field(default=None, ge=0, le=200)
    notes: str | None = Field(default=None, max_length=3000)

    @model_validator(mode="after")
    def validate_trip_schedule(self) -> TripCreateRequest:
        if self.departure_stop_id == self.arrival_stop_id:
            raise ValueError("Departure and arrival stops must be different.")

        if self.scheduled_arrival_at <= self.departure_at:
            raise ValueError("Scheduled arrival must be later than departure.")

        return self


class TripUpdateRequest(APIModel):
    vehicle_id: UUID | None = None
    driver_id: UUID | None = None
    departure_stop_id: UUID | None = None
    arrival_stop_id: UUID | None = None
    departure_at: datetime | None = None
    scheduled_arrival_at: datetime | None = None
    actual_departure_at: datetime | None = None
    actual_arrival_at: datetime | None = None
    fare: Decimal | None = Field(default=None, ge=0, max_digits=12, decimal_places=2)
    currency: CurrencyCodeStr | None = None
    status: TripStatus | None = None
    available_seats: int | None = Field(default=None, ge=0, le=200)
    notes: str | None = Field(default=None, max_length=3000)


class TripSearchRequest(APIModel):
    origin_stop_id: UUID
    destination_stop_id: UUID
    travel_date: datetime
    passenger_count: int = Field(default=1, ge=1, le=20)
    max_fare: Decimal | None = Field(default=None, ge=0, max_digits=12, decimal_places=2)
    company_id: UUID | None = None


class TripResponse(APIModel):
    id: UUID
    route_id: UUID
    vehicle_id: UUID
    driver_id: UUID | None = None
    departure_stop_id: UUID
    arrival_stop_id: UUID
    departure_at: datetime
    scheduled_arrival_at: datetime
    actual_departure_at: datetime | None = None
    actual_arrival_at: datetime | None = None
    fare: Decimal
    currency: str
    status: TripStatus
    available_seats: int | None = None
    notes: str | None = None
    created_at: datetime
    updated_at: datetime


class TripDetailsResponse(TripResponse):
    route: RouteResponse | None = None
    vehicle: VehicleResponse | None = None
    departure_stop: StopResponse | None = None
    arrival_stop: StopResponse | None = None


# ============================================================
# 9. TRIP SEATS
# ============================================================

class TripSeatCreateRequest(APIModel):
    seat_label: Annotated[str, StringConstraints(min_length=1, max_length=20)]
    seat_status: SeatStatus = SeatStatus.AVAILABLE
    seat_class: Annotated[str, StringConstraints(min_length=1, max_length=30)] = "standard"
    extra_fare: Decimal = Field(default=Decimal("0.00"), ge=0, max_digits=12, decimal_places=2)


class TripSeatUpdateRequest(APIModel):
    seat_status: SeatStatus | None = None
    seat_class: Annotated[str, StringConstraints(min_length=1, max_length=30)] | None = None
    extra_fare: Decimal | None = Field(default=None, ge=0, max_digits=12, decimal_places=2)


class TripSeatResponse(APIModel):
    id: UUID
    trip_id: UUID
    seat_label: str
    seat_status: SeatStatus
    seat_class: str
    extra_fare: Decimal
    created_at: datetime
    updated_at: datetime


# ============================================================
# 10. BOOKINGS
# ============================================================

class BookingCreateRequest(APIModel):
    trip_id: UUID
    seat_ids: list[UUID] = Field(min_length=1, max_length=20)
    passenger_name: Annotated[str, StringConstraints(min_length=2, max_length=150)]
    passenger_phone: PhoneStr
    passenger_email: EmailStr | None = None

    @field_validator("seat_ids")
    @classmethod
    def ensure_unique_seats(cls, value: list[UUID]) -> list[UUID]:
        if len(value) != len(set(value)):
            raise ValueError("A seat cannot be selected more than once.")
        return value


class BookingCancelRequest(APIModel):
    reason: str | None = Field(default=None, max_length=1000)


class BookingSeatResponse(APIModel):
    id: UUID
    booking_id: UUID
    trip_seat_id: UUID
    seat_price: Decimal
    created_at: datetime


class BookingResponse(APIModel):
    id: UUID
    booking_reference: str
    user_id: UUID
    trip_id: UUID
    passenger_name: str
    passenger_phone: str
    passenger_email: EmailStr | None = None
    seat_count: int
    subtotal: Decimal
    service_fee: Decimal
    discount_amount: Decimal
    total_amount: Decimal
    currency: str
    status: BookingStatus
    expires_at: datetime | None = None
    confirmed_at: datetime | None = None
    cancelled_at: datetime | None = None
    cancellation_reason: str | None = None
    created_at: datetime
    updated_at: datetime


class BookingDetailsResponse(BookingResponse):
    seats: list[BookingSeatResponse] = Field(default_factory=list)
    trip: TripResponse | None = None


# ============================================================
# 11. PAYMENTS
# ============================================================

class PaymentInitiateRequest(APIModel):
    booking_id: UUID
    method: PaymentMethod
    idempotency_key: IdempotencyKeyStr
    phone_number: PhoneStr | None = None
    bank_code: BankCodeStr | None = None
    bank_name: Annotated[str, StringConstraints(min_length=2, max_length=150)] | None = None

    @field_validator("phone_number")
    @classmethod
    def validate_ethiopian_wallet_phone(cls, value: str | None) -> str | None:
        if value is None:
            return None
        normalized = re.sub(r"[\s-]", "", value)
        if not _ETHIOPIAN_PHONE_RE.match(normalized):
            raise ValueError("Provide a valid Ethiopian mobile number.")
        return normalized

    @model_validator(mode="after")
    def validate_method_metadata(self) -> PaymentInitiateRequest:
        method_value = (
            self.method.value if isinstance(self.method, PaymentMethod) else str(self.method)
        )
        if method_value == PaymentMethod.BANK_CARD.value and not (self.bank_code or self.bank_name):
            raise ValueError("Bank selection is required when paying by bank card.")
        return self


class PaymentProviderCallbackRequest(APIModel):
    """
    Normalized provider callback payload.

    A real payment integration must also verify the provider's
    signature, transaction status, merchant reference, currency,
    and amount on the server before confirming a booking.
    """

    provider_transaction_id: Annotated[str, StringConstraints(min_length=1, max_length=255)]
    merchant_reference: Annotated[str, StringConstraints(min_length=1, max_length=255)]
    status: PaymentStatus
    amount: Decimal = Field(ge=0, max_digits=12, decimal_places=2)
    currency: CurrencyCodeStr
    provider_data: dict[str, Any] = Field(default_factory=dict)


class PaymentResponse(APIModel):
    id: UUID
    booking_id: UUID
    user_id: UUID
    method: PaymentMethod
    provider_name: str | None = None
    provider_transaction_id: str | None = None
    merchant_reference: str
    amount: Decimal
    currency: str
    status: PaymentStatus
    initiated_at: datetime
    completed_at: datetime | None = None
    created_at: datetime
    updated_at: datetime


class PaymentStatusResponse(APIModel):
    payment_id: UUID
    booking_id: UUID
    status: PaymentStatus
    amount: Decimal
    currency: str
    merchant_reference: str


class RefundRequest(APIModel):
    payment_id: UUID
    amount: Decimal = Field(gt=0, max_digits=12, decimal_places=2)
    reason: Annotated[str, StringConstraints(min_length=3, max_length=1000)]


# ============================================================
# 12. ELECTRONIC TICKETS AND QR VALIDATION
# ============================================================

class TicketResponse(APIModel):
    id: UUID
    booking_id: UUID
    booking_seat_id: UUID
    ticket_number: str
    status: TicketStatus
    issued_at: datetime
    used_at: datetime | None = None
    expires_at: datetime | None = None


class TicketDetailsResponse(TicketResponse):
    booking: BookingResponse | None = None
    trip: TripResponse | None = None
    seat: TripSeatResponse | None = None


class TicketValidationRequest(APIModel):
    qr_token: Annotated[str, StringConstraints(min_length=10, max_length=4096)]


class TicketValidationResponse(APIModel):
    valid: bool
    message: str
    ticket_number: str | None = None
    status: TicketStatus | None = None
    trip_id: UUID | None = None
    seat_label: str | None = None


# ============================================================
# 13. NOTIFICATIONS
# ============================================================

class NotificationCreateRequest(APIModel):
    user_id: UUID
    title: Annotated[str, StringConstraints(min_length=1, max_length=180)]
    message: Annotated[str, StringConstraints(min_length=1, max_length=5000)]
    notification_type: Annotated[str, StringConstraints(min_length=1, max_length=50)]
    related_booking_id: UUID | None = None
    data: dict[str, Any] = Field(default_factory=dict)


class NotificationUpdateRequest(APIModel):
    status: NotificationStatus


class NotificationResponse(APIModel):
    id: UUID
    user_id: UUID
    title: str
    message: str
    notification_type: str
    status: NotificationStatus
    related_booking_id: UUID | None = None
    data: dict[str, Any]
    read_at: datetime | None = None
    created_at: datetime


# ============================================================
# 14. SUPPORT REQUESTS
# ============================================================

class SupportRequestCreateRequest(APIModel):
    booking_id: UUID | None = None
    subject: Annotated[str, StringConstraints(min_length=3, max_length=180)]
    message: Annotated[str, StringConstraints(min_length=10, max_length=10000)]
    priority: Annotated[str, StringConstraints(pattern=r"^(low|normal|high|urgent)$")] = "normal"


class SupportRequestUpdateRequest(APIModel):
    status: Annotated[str, StringConstraints(pattern=r"^(open|in_progress|resolved|closed)$")] | None = None
    priority: Annotated[str, StringConstraints(pattern=r"^(low|normal|high|urgent)$")] | None = None
    assigned_to: UUID | None = None
    resolution: str | None = Field(default=None, max_length=10000)


class SupportRequestResponse(APIModel):
    id: UUID
    user_id: UUID
    booking_id: UUID | None = None
    subject: str
    message: str
    status: str
    priority: str
    assigned_to: UUID | None = None
    resolution: str | None = None
    created_at: datetime
    updated_at: datetime


# ============================================================
# 15. MANAGEMENT AND AUDIT LOGS
# ============================================================

class UserRoleUpdateRequest(APIModel):
    role: UserRole


class UserStatusUpdateRequest(APIModel):
    status: AccountStatus


class AuditLogResponse(APIModel):
    id: int
    actor_user_id: UUID | None = None
    action: str
    entity_type: str
    entity_id: str | None = None
    ip_address: str | None = None
    details: dict[str, Any]
    created_at: datetime


# ============================================================
# 16. HEALTH AND SERVICE STATUS
# ============================================================

class HealthResponse(APIModel):
    status: str
    service: str
    version: str
    database: str | None = None
    postgis: str | None = None
    timestamp: datetime | None = None