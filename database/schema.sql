
-- ============================================================
-- SmartTrip Ethiopia
-- Database: smarttrip_ethiopia
-- Engine: PostgreSQL 18 + PostGIS
-- File: database/schema.sql
-- ============================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ------------------------------------------------------------
-- 1. ENUM TYPES
-- ------------------------------------------------------------

CREATE TYPE user_role AS ENUM (
    'passenger',
    'operator',
    'admin',
    'driver',
    'support'
);

CREATE TYPE account_status AS ENUM (
    'active',
    'pending',
    'suspended',
    'deactivated'
);

CREATE TYPE vehicle_status AS ENUM (
    'active',
    'maintenance',
    'inactive'
);

CREATE TYPE trip_status AS ENUM (
    'scheduled',
    'boarding',
    'departed',
    'completed',
    'cancelled',
    'delayed'
);

CREATE TYPE booking_status AS ENUM (
    'pending_payment',
    'confirmed',
    'cancelled',
    'expired',
    'completed'
);

CREATE TYPE seat_status AS ENUM (
    'available',
    'reserved',
    'booked',
    'unavailable'
);

CREATE TYPE payment_status AS ENUM (
    'pending',
    'processing',
    'successful',
    'failed',
    'cancelled',
    'refunded',
    'partially_refunded'
);

CREATE TYPE payment_method AS ENUM (
    'telebirr',
    'cbe_birr',
    'amole',
    'bank_transfer',
    'other'
);

CREATE TYPE ticket_status AS ENUM (
    'valid',
    'used',
    'cancelled',
    'expired'
);

CREATE TYPE notification_status AS ENUM (
    'unread',
    'read',
    'archived'
);

-- ------------------------------------------------------------
-- 2. SHARED UPDATED-AT TRIGGER
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

-- ------------------------------------------------------------
-- 3. USERS
-- ------------------------------------------------------------

CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name VARCHAR(150) NOT NULL,
    email VARCHAR(255),
    phone VARCHAR(30) NOT NULL,
    password_hash TEXT NOT NULL,
    role user_role NOT NULL DEFAULT 'passenger',
    status account_status NOT NULL DEFAULT 'pending',
    email_verified_at TIMESTAMPTZ,
    phone_verified_at TIMESTAMPTZ,
    profile_image_url TEXT,
    preferred_language VARCHAR(10) NOT NULL DEFAULT 'en',
    last_login_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,

    CONSTRAINT users_email_unique UNIQUE (email),
    CONSTRAINT users_phone_unique UNIQUE (phone),
    CONSTRAINT users_full_name_not_empty
        CHECK (length(trim(full_name)) > 0),
    CONSTRAINT users_email_not_empty
        CHECK (email IS NULL OR length(trim(email)) > 0),
    CONSTRAINT users_phone_not_empty
        CHECK (length(trim(phone)) > 0)
);

CREATE INDEX idx_users_role ON users(role);
CREATE INDEX idx_users_status ON users(status);

-- ------------------------------------------------------------
-- 4. TRANSPORT COMPANIES / OPERATORS
-- ------------------------------------------------------------

CREATE TABLE transport_companies (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_name VARCHAR(180) NOT NULL,
    registration_number VARCHAR(100) UNIQUE,
    contact_phone VARCHAR(30) NOT NULL,
    contact_email VARCHAR(255),
    address TEXT,
    logo_url TEXT,
    description TEXT,
    is_verified BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE company_members (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id UUID NOT NULL
        REFERENCES transport_companies(id) ON DELETE CASCADE,
    user_id UUID NOT NULL
        REFERENCES users(id) ON DELETE RESTRICT,
    member_role VARCHAR(30) NOT NULL DEFAULT 'staff',
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT company_member_role_check
        CHECK (member_role IN ('owner', 'manager', 'staff', 'dispatcher')),
    CONSTRAINT company_member_unique UNIQUE (company_id, user_id)
);

CREATE INDEX idx_company_members_user ON company_members(user_id);

-- ------------------------------------------------------------
-- 5. VEHICLES / BUSES
-- ------------------------------------------------------------

CREATE TABLE vehicles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id UUID NOT NULL
        REFERENCES transport_companies(id) ON DELETE RESTRICT,
    registration_plate VARCHAR(40) NOT NULL UNIQUE,
    fleet_number VARCHAR(50),
    make VARCHAR(100),
    model VARCHAR(100),
    manufacture_year SMALLINT,
    vehicle_type VARCHAR(50) NOT NULL DEFAULT 'bus',
    seat_capacity INTEGER NOT NULL,
    status vehicle_status NOT NULL DEFAULT 'active',
    amenities JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT vehicle_capacity_positive CHECK (seat_capacity > 0),
    CONSTRAINT vehicle_year_valid
        CHECK (manufacture_year IS NULL OR
               manufacture_year BETWEEN 1950 AND 2100)
);

CREATE INDEX idx_vehicles_company ON vehicles(company_id);
CREATE INDEX idx_vehicles_status ON vehicles(status);

-- ------------------------------------------------------------
-- 6. STOPS / TERMINALS
-- Coordinates use WGS84 (SRID 4326).
-- Point geography uses longitude, latitude order.
-- ------------------------------------------------------------

CREATE TABLE stops (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    stop_name VARCHAR(180) NOT NULL,
    city VARCHAR(120) NOT NULL,
    region VARCHAR(120),
    address TEXT,
    location GEOGRAPHY(POINT, 4326) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT stop_name_city_unique UNIQUE (stop_name, city)
);

CREATE INDEX idx_stops_location
    ON stops USING GIST(location);

CREATE INDEX idx_stops_city ON stops(city);
CREATE INDEX idx_stops_region ON stops(region);

-- ------------------------------------------------------------
-- 7. ROUTES
-- route_path is an optional geographic line representing
-- the route. Actual road navigation requires routing data/API.
-- ------------------------------------------------------------

CREATE TABLE routes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    company_id UUID NOT NULL
        REFERENCES transport_companies(id) ON DELETE RESTRICT,
    route_name VARCHAR(180) NOT NULL,
    origin_stop_id UUID NOT NULL
        REFERENCES stops(id) ON DELETE RESTRICT,
    destination_stop_id UUID NOT NULL
        REFERENCES stops(id) ON DELETE RESTRICT,
    distance_km NUMERIC(9,2),
    estimated_duration_minutes INTEGER,
    route_path GEOMETRY(LINESTRING, 4326),
    description TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT route_different_endpoints
        CHECK (origin_stop_id <> destination_stop_id),
    CONSTRAINT route_distance_positive
        CHECK (distance_km IS NULL OR distance_km > 0),
    CONSTRAINT route_duration_positive
        CHECK (estimated_duration_minutes IS NULL
               OR estimated_duration_minutes > 0)
);

CREATE INDEX idx_routes_company ON routes(company_id);
CREATE INDEX idx_routes_endpoints
    ON routes(origin_stop_id, destination_stop_id);
CREATE INDEX idx_routes_path
    ON routes USING GIST(route_path);

-- Intermediate stops and their order on a route.
CREATE TABLE route_stops (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    route_id UUID NOT NULL
        REFERENCES routes(id) ON DELETE CASCADE,
    stop_id UUID NOT NULL
        REFERENCES stops(id) ON DELETE RESTRICT,
    stop_order INTEGER NOT NULL,
    distance_from_origin_km NUMERIC(9,2),
    arrival_offset_minutes INTEGER,
    departure_offset_minutes INTEGER,

    CONSTRAINT route_stop_order_positive CHECK (stop_order > 0),
    CONSTRAINT route_stop_order_unique UNIQUE (route_id, stop_order),
    CONSTRAINT route_stop_pair_unique UNIQUE (route_id, stop_id),
    CONSTRAINT route_stop_distance_valid
        CHECK (distance_from_origin_km IS NULL
               OR distance_from_origin_km >= 0),
    CONSTRAINT route_stop_arrival_valid
        CHECK (arrival_offset_minutes IS NULL
               OR arrival_offset_minutes >= 0),
    CONSTRAINT route_stop_departure_valid
        CHECK (departure_offset_minutes IS NULL
               OR departure_offset_minutes >= 0)
);

CREATE INDEX idx_route_stops_stop ON route_stops(stop_id);

-- ------------------------------------------------------------
-- 8. TRIPS / DEPARTURE SCHEDULES
-- All timestamps are timezone-aware.
-- Store departure and arrival as actual instants.
-- ------------------------------------------------------------

CREATE TABLE trips (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    route_id UUID NOT NULL
        REFERENCES routes(id) ON DELETE RESTRICT,
    vehicle_id UUID NOT NULL
        REFERENCES vehicles(id) ON DELETE RESTRICT,
    driver_id UUID
        REFERENCES users(id) ON DELETE SET NULL,
    departure_stop_id UUID NOT NULL
        REFERENCES stops(id) ON DELETE RESTRICT,
    arrival_stop_id UUID NOT NULL
        REFERENCES stops(id) ON DELETE RESTRICT,
    departure_at TIMESTAMPTZ NOT NULL,
    scheduled_arrival_at TIMESTAMPTZ NOT NULL,
    actual_departure_at TIMESTAMPTZ,
    actual_arrival_at TIMESTAMPTZ,
    fare NUMERIC(12,2) NOT NULL,
    currency CHAR(3) NOT NULL DEFAULT 'ETB',
    status trip_status NOT NULL DEFAULT 'scheduled',
    available_seats INTEGER,
    notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT trip_different_endpoints
        CHECK (departure_stop_id <> arrival_stop_id),
    CONSTRAINT trip_arrival_after_departure
        CHECK (scheduled_arrival_at > departure_at),
    CONSTRAINT trip_fare_nonnegative CHECK (fare >= 0),
    CONSTRAINT trip_available_seats_nonnegative
        CHECK (available_seats IS NULL OR available_seats >= 0)
);

CREATE INDEX idx_trips_departure ON trips(departure_at);
CREATE INDEX idx_trips_route_departure ON trips(route_id, departure_at);
CREATE INDEX idx_trips_status_departure ON trips(status, departure_at);
CREATE INDEX idx_trips_vehicle ON trips(vehicle_id);

-- ------------------------------------------------------------
-- 9. SEATS ASSIGNED TO EACH TRIP
-- A seat belongs to one trip, not permanently to a booking.
-- Booking logic must lock the seat row in a transaction.
-- ------------------------------------------------------------

CREATE TABLE trip_seats (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    trip_id UUID NOT NULL
        REFERENCES trips(id) ON DELETE RESTRICT,
    seat_label VARCHAR(20) NOT NULL,
    seat_status seat_status NOT NULL DEFAULT 'available',
    seat_class VARCHAR(30) NOT NULL DEFAULT 'standard',
    extra_fare NUMERIC(12,2) NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT trip_seat_unique UNIQUE (trip_id, seat_label),
    CONSTRAINT trip_seat_extra_fare_nonnegative CHECK (extra_fare >= 0)
);

CREATE INDEX idx_trip_seats_availability
    ON trip_seats(trip_id, seat_status);

-- ------------------------------------------------------------
-- 10. BOOKINGS
-- ------------------------------------------------------------

CREATE TABLE bookings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_reference VARCHAR(30) NOT NULL UNIQUE,
    user_id UUID NOT NULL
        REFERENCES users(id) ON DELETE RESTRICT,
    trip_id UUID NOT NULL
        REFERENCES trips(id) ON DELETE RESTRICT,
    passenger_name VARCHAR(150) NOT NULL,
    passenger_phone VARCHAR(30) NOT NULL,
    passenger_email VARCHAR(255),
    seat_count INTEGER NOT NULL,
    subtotal NUMERIC(12,2) NOT NULL,
    service_fee NUMERIC(12,2) NOT NULL DEFAULT 0,
    discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0,
    total_amount NUMERIC(12,2) NOT NULL,
    currency CHAR(3) NOT NULL DEFAULT 'ETB',
    status booking_status NOT NULL DEFAULT 'pending_payment',
    expires_at TIMESTAMPTZ,
    confirmed_at TIMESTAMPTZ,
    cancelled_at TIMESTAMPTZ,
    cancellation_reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT booking_seat_count_positive CHECK (seat_count > 0),
    CONSTRAINT booking_subtotal_nonnegative CHECK (subtotal >= 0),
    CONSTRAINT booking_fee_nonnegative CHECK (service_fee >= 0),
    CONSTRAINT booking_discount_nonnegative CHECK (discount_amount >= 0),
    CONSTRAINT booking_total_nonnegative CHECK (total_amount >= 0),
    CONSTRAINT booking_amounts_consistent
        CHECK (total_amount = subtotal + service_fee - discount_amount),
    CONSTRAINT booking_discount_within_subtotal
        CHECK (discount_amount <= subtotal + service_fee)
);

CREATE INDEX idx_bookings_user_created
    ON bookings(user_id, created_at DESC);
CREATE INDEX idx_bookings_trip_status
    ON bookings(trip_id, status);
CREATE INDEX idx_bookings_expiry
    ON bookings(expires_at)
    WHERE status = 'pending_payment';

-- ------------------------------------------------------------
-- 11. BOOKED SEATS
-- Application code must atomically reserve trip_seats and
-- create booking_seats inside a transaction.
-- ------------------------------------------------------------

CREATE TABLE booking_seats (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id UUID NOT NULL
        REFERENCES bookings(id) ON DELETE RESTRICT,
    trip_seat_id UUID NOT NULL
        REFERENCES trip_seats(id) ON DELETE RESTRICT,
    seat_price NUMERIC(12,2) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT booking_seat_once_per_booking
        UNIQUE (booking_id, trip_seat_id),
    CONSTRAINT booking_seat_price_nonnegative
        CHECK (seat_price >= 0)
);

CREATE INDEX idx_booking_seats_trip_seat
    ON booking_seats(trip_seat_id);

-- ------------------------------------------------------------
-- 12. PAYMENTS
-- Never store bank PINs, card security codes, or payment
-- provider passwords in this table.
-- ------------------------------------------------------------

CREATE TABLE payments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id UUID NOT NULL
        REFERENCES bookings(id) ON DELETE RESTRICT,
    user_id UUID NOT NULL
        REFERENCES users(id) ON DELETE RESTRICT,
    method payment_method NOT NULL,
    provider_name VARCHAR(100),
    provider_transaction_id VARCHAR(255),
    merchant_reference VARCHAR(255) NOT NULL UNIQUE,
    amount NUMERIC(12,2) NOT NULL,
    currency CHAR(3) NOT NULL DEFAULT 'ETB',
    status payment_status NOT NULL DEFAULT 'pending',
    idempotency_key VARCHAR(255) UNIQUE,
    provider_response JSONB,
    failure_reason TEXT,
    initiated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    completed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT payment_amount_positive CHECK (amount > 0)
);

CREATE UNIQUE INDEX idx_payment_provider_transaction
    ON payments(provider_name, provider_transaction_id)
    WHERE provider_transaction_id IS NOT NULL;

CREATE INDEX idx_payments_booking_created
    ON payments(booking_id, created_at DESC);
CREATE INDEX idx_payments_status ON payments(status);

-- ------------------------------------------------------------
-- 13. DIGITAL TICKETS
-- Generate QR tokens securely in the backend.
-- A QR token is not proof of payment by itself.
-- ------------------------------------------------------------

CREATE TABLE tickets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id UUID NOT NULL
        REFERENCES bookings(id) ON DELETE RESTRICT,
    booking_seat_id UUID NOT NULL UNIQUE
        REFERENCES booking_seats(id) ON DELETE RESTRICT,
    ticket_number VARCHAR(40) NOT NULL UNIQUE,
    qr_token_hash TEXT NOT NULL UNIQUE,
    status ticket_status NOT NULL DEFAULT 'valid',
    issued_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    used_at TIMESTAMPTZ,
    validated_by UUID REFERENCES users(id) ON DELETE SET NULL,
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_tickets_booking ON tickets(booking_id);
CREATE INDEX idx_tickets_status ON tickets(status);

-- ------------------------------------------------------------
-- 14. NOTIFICATIONS
-- ------------------------------------------------------------

CREATE TABLE notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL
        REFERENCES users(id) ON DELETE CASCADE,
    title VARCHAR(180) NOT NULL,
    message TEXT NOT NULL,
    notification_type VARCHAR(50) NOT NULL DEFAULT 'general',
    status notification_status NOT NULL DEFAULT 'unread',
    related_booking_id UUID
        REFERENCES bookings(id) ON DELETE SET NULL,
    data JSONB NOT NULL DEFAULT '{}'::jsonb,
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_notifications_user_created
    ON notifications(user_id, created_at DESC);
CREATE INDEX idx_notifications_unread
    ON notifications(user_id, status)
    WHERE status = 'unread';

-- ------------------------------------------------------------
-- 15. SUPPORT REQUESTS
-- ------------------------------------------------------------

CREATE TABLE support_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL
        REFERENCES users(id) ON DELETE RESTRICT,
    booking_id UUID
        REFERENCES bookings(id) ON DELETE SET NULL,
    subject VARCHAR(180) NOT NULL,
    message TEXT NOT NULL,
    status VARCHAR(30) NOT NULL DEFAULT 'open',
    priority VARCHAR(20) NOT NULL DEFAULT 'normal',
    assigned_to UUID REFERENCES users(id) ON DELETE SET NULL,
    resolution TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT support_status_valid
        CHECK (status IN ('open', 'in_progress', 'resolved', 'closed')),
    CONSTRAINT support_priority_valid
        CHECK (priority IN ('low', 'normal', 'high', 'urgent'))
);

CREATE INDEX idx_support_user_created
    ON support_requests(user_id, created_at DESC);
CREATE INDEX idx_support_status ON support_requests(status);

-- ------------------------------------------------------------
-- 16. AUDIT LOGS
-- Record important actions from the backend.
-- Do not store passwords, payment secrets, or access tokens.
-- ------------------------------------------------------------

CREATE TABLE audit_logs (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    actor_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    action VARCHAR(100) NOT NULL,
    entity_type VARCHAR(100) NOT NULL,
    entity_id TEXT,
    ip_address INET,
    details JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_audit_actor_created
    ON audit_logs(actor_user_id, created_at DESC);
CREATE INDEX idx_audit_entity
    ON audit_logs(entity_type, entity_id);
CREATE INDEX idx_audit_created ON audit_logs(created_at DESC);

-- ------------------------------------------------------------
-- 17. UPDATED-AT TRIGGERS
-- ------------------------------------------------------------

CREATE TRIGGER trg_users_updated_at
BEFORE UPDATE ON users
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_companies_updated_at
BEFORE UPDATE ON transport_companies
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_vehicles_updated_at
BEFORE UPDATE ON vehicles
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_stops_updated_at
BEFORE UPDATE ON stops
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_routes_updated_at
BEFORE UPDATE ON routes
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_trips_updated_at
BEFORE UPDATE ON trips
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_trip_seats_updated_at
BEFORE UPDATE ON trip_seats
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_bookings_updated_at
BEFORE UPDATE ON bookings
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_payments_updated_at
BEFORE UPDATE ON payments
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_support_updated_at
BEFORE UPDATE ON support_requests
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

COMMIT;

-- End of SmartTrip Ethiopia schema.
