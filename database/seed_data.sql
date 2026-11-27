
-- ============================================================
-- SmartTrip Ethiopia - Development Seed Data
-- File: database/seed_data.sql
-- Database: PostgreSQL 18 + PostGIS
--
-- Seeds:
--   1. Transport companies
--   2. Bus stations / stops
--   3. Vehicles
--   4. Routes and route stops
--   5. Trips
--   6. Trip seats
--
-- This script does not create or alter tables.
-- Fixed UUIDs make repeated runs largely idempotent.
-- Demo data only: do not treat as real schedules.
-- ============================================================

BEGIN;

-- ============================================================
-- 1. TRANSPORT COMPANIES
-- ============================================================

INSERT INTO transport_companies (
    id,
    company_name,
    registration_number,
    contact_phone,
    contact_email,
    address,
    logo_url,
    description,
    is_verified,
    is_active,
    created_at,
    updated_at
)
VALUES
(
    '10000000-0000-4000-8000-000000000001',
    'SmartTrip Demo Transport',
    'DEMO-REG-001',
    '+251911000001',
    'demo1@example.com',
    'Addis Ababa, Ethiopia',
    NULL,
    'Demonstration transport company for SmartTrip development.',
    TRUE,
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '10000000-0000-4000-8000-000000000002',
    'Ethiopian Highlands Transport',
    'DEMO-REG-002',
    '+251911000002',
    'demo2@example.com',
    'Bahir Dar, Ethiopia',
    NULL,
    'Demonstration intercity passenger transport company.',
    TRUE,
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '10000000-0000-4000-8000-000000000003',
    'Blue Nile Passenger Transport',
    'DEMO-REG-003',
    '+251911000003',
    'demo3@example.com',
    'Gondar, Ethiopia',
    NULL,
    'Demonstration passenger transport company.',
    TRUE,
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
)
ON CONFLICT DO NOTHING;


-- ============================================================
-- 2. TRANSPORT STOPS
-- PostGIS geography POINT uses longitude, latitude (SRID 4326).
-- Coordinates are approximate demonstration locations.
-- ============================================================

INSERT INTO stops (
    id,
    stop_name,
    city,
    region,
    address,
    location,
    is_active,
    created_at,
    updated_at
)
VALUES
(
    '20000000-0000-4000-8000-000000000001',
    'Addis Ababa Bus Station',
    'Addis Ababa',
    'Addis Ababa',
    'Central Addis Ababa, Ethiopia',
    ST_SetSRID(ST_MakePoint(38.7578, 9.0192), 4326)::geography,
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '20000000-0000-4000-8000-000000000002',
    'Bahir Dar Bus Station',
    'Bahir Dar',
    'Amhara',
    'Bahir Dar, Ethiopia',
    ST_SetSRID(ST_MakePoint(37.3907, 11.5742), 4326)::geography,
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '20000000-0000-4000-8000-000000000003',
    'Injibara Bus Station',
    'Injibara',
    'Amhara',
    'Injibara, Awi Zone, Ethiopia',
    ST_SetSRID(ST_MakePoint(36.9184, 10.9504), 4326)::geography,
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '20000000-0000-4000-8000-000000000004',
    'Gondar Bus Station',
    'Gondar',
    'Amhara',
    'Gondar, Ethiopia',
    ST_SetSRID(ST_MakePoint(37.4670, 12.6030), 4326)::geography,
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '20000000-0000-4000-8000-000000000005',
    'Debre Markos Bus Station',
    'Debre Markos',
    'Amhara',
    'Debre Markos, Ethiopia',
    ST_SetSRID(ST_MakePoint(37.7180, 10.3330), 4326)::geography,
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
)
ON CONFLICT DO NOTHING;


-- ============================================================
-- 3. VEHICLES
-- ============================================================

INSERT INTO vehicles (
    id,
    company_id,
    registration_plate,
    fleet_number,
    make,
    model,
    manufacture_year,
    vehicle_type,
    seat_capacity,
    status,
    amenities,
    created_at,
    updated_at
)
VALUES
(
    '30000000-0000-4000-8000-000000000001',
    '10000000-0000-4000-8000-000000000001',
    'ET-DEMO-001',
    'FLEET-001',
    'Demo Manufacturer',
    'Intercity Coach A',
    2024,
    'bus',
    45,
    'active',
    '{"air_conditioning": true, "wifi": false, "usb_charging": true}'::jsonb,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '30000000-0000-4000-8000-000000000002',
    '10000000-0000-4000-8000-000000000002',
    'ET-DEMO-002',
    'FLEET-002',
    'Demo Manufacturer',
    'Intercity Coach B',
    2023,
    'bus',
    50,
    'active',
    '{"air_conditioning": true, "wifi": true, "usb_charging": true}'::jsonb,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '30000000-0000-4000-8000-000000000003',
    '10000000-0000-4000-8000-000000000003',
    'ET-DEMO-003',
    'FLEET-003',
    'Demo Manufacturer',
    'Intercity Coach C',
    2022,
    'bus',
    40,
    'active',
    '{"air_conditioning": true, "wifi": false, "usb_charging": false}'::jsonb,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
)
ON CONFLICT DO NOTHING;


-- ============================================================
-- 4. ROUTES
-- route_path is a PostGIS GEOMETRY(LINESTRING, 4326).
-- Lines are approximate illustrative paths, not navigation data.
-- ============================================================

INSERT INTO routes (
    id,
    company_id,
    route_name,
    origin_stop_id,
    destination_stop_id,
    distance_km,
    estimated_duration_minutes,
    route_path,
    description,
    is_active,
    created_at,
    updated_at
)
VALUES
(
    '40000000-0000-4000-8000-000000000001',
    '10000000-0000-4000-8000-000000000001',
    'Addis Ababa - Bahir Dar',
    '20000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000002',
    565.00,
    600,
    ST_GeomFromText(
        'LINESTRING(38.7578 9.0192, 37.7180 10.3330, 37.3907 11.5742)',
        4326
    ),
    'Demo intercity route via Debre Markos.',
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '40000000-0000-4000-8000-000000000002',
    '10000000-0000-4000-8000-000000000002',
    'Bahir Dar - Injibara',
    '20000000-0000-4000-8000-000000000002',
    '20000000-0000-4000-8000-000000000003',
    115.00,
    150,
    ST_GeomFromText(
        'LINESTRING(37.3907 11.5742, 36.9184 10.9504)',
        4326
    ),
    'Demo route connecting Bahir Dar and Injibara.',
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '40000000-0000-4000-8000-000000000003',
    '10000000-0000-4000-8000-000000000003',
    'Bahir Dar - Gondar',
    '20000000-0000-4000-8000-000000000002',
    '20000000-0000-4000-8000-000000000004',
    175.00,
    210,
    ST_GeomFromText(
        'LINESTRING(37.3907 11.5742, 37.4670 12.6030)',
        4326
    ),
    'Demo route connecting Bahir Dar and Gondar.',
    TRUE,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
)
ON CONFLICT DO NOTHING;


-- ============================================================
-- 5. ROUTE STOPS
-- stop_order determines the sequence along each route.
-- ============================================================

INSERT INTO route_stops (
    id,
    route_id,
    stop_id,
    stop_order,
    distance_from_origin_km,
    arrival_offset_minutes,
    departure_offset_minutes
)
VALUES
(
    '50000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000001',
    1,
    0.00,
    NULL,
    0
),
(
    '50000000-0000-4000-8000-000000000002',
    '40000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000005',
    2,
    300.00,
    300,
    315
),
(
    '50000000-0000-4000-8000-000000000003',
    '40000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000002',
    3,
    565.00,
    600,
    NULL
),
(
    '50000000-0000-4000-8000-000000000004',
    '40000000-0000-4000-8000-000000000002',
    '20000000-0000-4000-8000-000000000002',
    1,
    0.00,
    NULL,
    0
),
(
    '50000000-0000-4000-8000-000000000005',
    '40000000-0000-4000-8000-000000000002',
    '20000000-0000-4000-8000-000000000003',
    2,
    115.00,
    150,
    NULL
),
(
    '50000000-0000-4000-8000-000000000006',
    '40000000-0000-4000-8000-000000000003',
    '20000000-0000-4000-8000-000000000002',
    1,
    0.00,
    NULL,
    0
),
(
    '50000000-0000-4000-8000-000000000007',
    '40000000-0000-4000-8000-000000000003',
    '20000000-0000-4000-8000-000000000004',
    2,
    175.00,
    210,
    NULL
)
ON CONFLICT DO NOTHING;


-- ============================================================
-- 6. TRIPS
-- Departure times are relative to execution date.
-- These are fictional development schedules.
-- ============================================================

INSERT INTO trips (
    id,
    route_id,
    vehicle_id,
    driver_id,
    departure_stop_id,
    arrival_stop_id,
    departure_at,
    scheduled_arrival_at,
    actual_departure_at,
    actual_arrival_at,
    fare,
    currency,
    status,
    available_seats,
    notes,
    created_at,
    updated_at
)
VALUES
(
    '60000000-0000-4000-8000-000000000001',
    '40000000-0000-4000-8000-000000000001',
    '30000000-0000-4000-8000-000000000001',
    NULL,
    '20000000-0000-4000-8000-000000000001',
    '20000000-0000-4000-8000-000000000002',
    date_trunc('day', CURRENT_TIMESTAMP) + INTERVAL '1 day' + INTERVAL '6 hours',
    date_trunc('day', CURRENT_TIMESTAMP) + INTERVAL '1 day' + INTERVAL '16 hours',
    NULL,
    NULL,
    1200.00,
    'ETB',
    'scheduled',
    45,
    'DEMO DATA - not a real departure.',
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '60000000-0000-4000-8000-000000000002',
    '40000000-0000-4000-8000-000000000002',
    '30000000-0000-4000-8000-000000000002',
    NULL,
    '20000000-0000-4000-8000-000000000002',
    '20000000-0000-4000-8000-000000000003',
    date_trunc('day', CURRENT_TIMESTAMP) + INTERVAL '1 day' + INTERVAL '8 hours',
    date_trunc('day', CURRENT_TIMESTAMP) + INTERVAL '1 day' + INTERVAL '10 hours 30 minutes',
    NULL,
    NULL,
    250.00,
    'ETB',
    'scheduled',
    50,
    'DEMO DATA - not a real departure.',
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
),
(
    '60000000-0000-4000-8000-000000000003',
    '40000000-0000-4000-8000-000000000003',
    '30000000-0000-4000-8000-000000000003',
    NULL,
    '20000000-0000-4000-8000-000000000002',
    '20000000-0000-4000-8000-000000000004',
    date_trunc('day', CURRENT_TIMESTAMP) + INTERVAL '2 days' + INTERVAL '7 hours',
    date_trunc('day', CURRENT_TIMESTAMP) + INTERVAL '2 days' + INTERVAL '10 hours 30 minutes',
    NULL,
    NULL,
    400.00,
    'ETB',
    'scheduled',
    40,
    'DEMO DATA - not a real departure.',
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
)
ON CONFLICT DO NOTHING;


-- ============================================================
-- 7. TRIP SEATS
-- Generate seats based on each trip's vehicle capacity.
-- Deterministic IDs prevent duplicate IDs on reruns.
-- ============================================================

INSERT INTO trip_seats (
    id,
    trip_id,
    seat_label,
    seat_status,
    seat_class,
    extra_fare,
    created_at,
    updated_at
)
SELECT
    md5(trip.id::text || ':' || seat_number::text)::uuid,
    trip.id,
    'S' || LPAD(seat_number::text, 2, '0'),
    'available',
    'standard',
    0.00,
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP
FROM trips AS trip
JOIN vehicles AS vehicle
    ON vehicle.id = trip.vehicle_id
CROSS JOIN LATERAL
    generate_series(1, vehicle.seat_capacity) AS seat_number
WHERE trip.id IN (
    '60000000-0000-4000-8000-000000000001',
    '60000000-0000-4000-8000-000000000002',
    '60000000-0000-4000-8000-000000000003'
)
ON CONFLICT DO NOTHING;


-- ============================================================
-- 8. VERIFICATION
-- ============================================================

SELECT 'transport_companies' AS table_name, COUNT(*) AS seeded_rows
FROM transport_companies
WHERE id IN (
    '10000000-0000-4000-8000-000000000001',
    '10000000-0000-4000-8000-000000000002',
    '10000000-0000-4000-8000-000000000003'
)

UNION ALL

SELECT 'stops', COUNT(*)
FROM stops
WHERE id BETWEEN
    '20000000-0000-4000-8000-000000000001'::uuid
    AND '20000000-0000-4000-8000-000000000005'::uuid

UNION ALL

SELECT 'vehicles', COUNT(*)
FROM vehicles
WHERE id BETWEEN
    '30000000-0000-4000-8000-000000000001'::uuid
    AND '30000000-0000-4000-8000-000000000003'::uuid

UNION ALL

SELECT 'routes', COUNT(*)
FROM routes
WHERE id BETWEEN
    '40000000-0000-4000-8000-000000000001'::uuid
    AND '40000000-0000-4000-8000-000000000003'::uuid

UNION ALL

SELECT 'trips', COUNT(*)
FROM trips
WHERE id BETWEEN
    '60000000-0000-4000-8000-000000000001'::uuid
    AND '60000000-0000-4000-8000-000000000003'::uuid

UNION ALL

SELECT 'trip_seats', COUNT(*)
FROM trip_seats
WHERE trip_id IN (
    '60000000-0000-4000-8000-000000000001',
    '60000000-0000-4000-8000-000000000002',
    '60000000-0000-4000-8000-000000000003'
);

COMMIT;
