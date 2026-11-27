
-- ============================================================
-- SmartTrip Ethiopia
-- File: database/useful_queries.sql
-- Database: PostgreSQL + PostGIS
-- Purpose: Common development and administration queries
-- ============================================================


-- 1. List active transport companies
SELECT
    id,
    company_name,
    contact_phone,
    contact_email,
    is_verified,
    is_active
FROM transport_companies
WHERE is_active = TRUE
ORDER BY company_name;


-- 2. List active bus stops
SELECT
    id,
    stop_name,
    city,
    region,
    address
FROM stops
WHERE is_active = TRUE
ORDER BY city, stop_name;


-- 3. Find routes between two cities
-- Replace the city names with the desired origin and destination.
SELECT
    r.id AS route_id,
    r.route_name,
    origin.stop_name AS origin_stop,
    origin.city AS origin_city,
    destination.stop_name AS destination_stop,
    destination.city AS destination_city,
    r.distance_km,
    r.estimated_duration_minutes,
    c.company_name
FROM routes AS r
JOIN stops AS origin
    ON origin.id = r.origin_stop_id
JOIN stops AS destination
    ON destination.id = r.destination_stop_id
JOIN transport_companies AS c
    ON c.id = r.company_id
WHERE r.is_active = TRUE
  AND origin.city ILIKE '%Addis Ababa%'
  AND destination.city ILIKE '%Bahir Dar%'
  AND c.is_active = TRUE
ORDER BY r.distance_km NULLS LAST;


-- 4. Find upcoming scheduled trips
SELECT
    t.id AS trip_id,
    r.route_name,
    origin.city AS departure_city,
    destination.city AS arrival_city,
    t.departure_at,
    t.scheduled_arrival_at,
    t.fare,
    t.currency,
    t.available_seats,
    v.registration_plate,
    c.company_name
FROM trips AS t
JOIN routes AS r
    ON r.id = t.route_id
JOIN stops AS origin
    ON origin.id = t.departure_stop_id
JOIN stops AS destination
    ON destination.id = t.arrival_stop_id
JOIN vehicles AS v
    ON v.id = t.vehicle_id
JOIN transport_companies AS c
    ON c.id = r.company_id
WHERE t.status = 'scheduled'
  AND t.departure_at > CURRENT_TIMESTAMP
  AND r.is_active = TRUE
  AND v.status = 'active'
  AND c.is_active = TRUE
ORDER BY t.departure_at;


-- 5. Search trips by departure city, destination city, and date
-- Change the two city names and the date as needed.
SELECT
    t.id AS trip_id,
    r.route_name,
    origin.city AS departure_city,
    destination.city AS arrival_city,
    t.departure_at,
    t.scheduled_arrival_at,
    t.fare,
    t.currency,
    t.available_seats
FROM trips AS t
JOIN routes AS r
    ON r.id = t.route_id
JOIN stops AS origin
    ON origin.id = t.departure_stop_id
JOIN stops AS destination
    ON destination.id = t.arrival_stop_id
WHERE origin.city ILIKE '%Addis Ababa%'
  AND destination.city ILIKE '%Bahir Dar%'
  AND t.departure_at >= DATE '2026-11-01'
  AND t.departure_at < DATE '2026-11-02'
  AND t.status = 'scheduled'
  AND t.available_seats > 0
ORDER BY t.departure_at;


-- 6. Display available seats for a trip
-- Replace the trip UUID with an actual trip ID.
SELECT
    ts.id AS trip_seat_id,
    ts.seat_label,
    ts.seat_class,
    ts.extra_fare
FROM trip_seats AS ts
WHERE ts.trip_id =
    '60000000-0000-0000-0000-000000000001'::UUID
  AND ts.seat_status = 'available'
ORDER BY ts.seat_label;


-- 7. Count available seats for each upcoming trip
SELECT
    t.id AS trip_id,
    r.route_name,
    t.departure_at,
    COUNT(ts.id) FILTER (
        WHERE ts.seat_status = 'available'
    ) AS available_seat_count,
    t.fare,
    t.currency
FROM trips AS t
JOIN routes AS r
    ON r.id = t.route_id
LEFT JOIN trip_seats AS ts
    ON ts.trip_id = t.id
WHERE t.departure_at > CURRENT_TIMESTAMP
  AND t.status = 'scheduled'
GROUP BY
    t.id,
    r.route_name,
    t.departure_at,
    t.fare,
    t.currency
ORDER BY t.departure_at;


-- 8. View a passenger's bookings
-- Replace the phone number with the passenger's phone number.
SELECT
    b.id AS booking_id,
    b.booking_reference,
    b.passenger_name,
    b.passenger_phone,
    r.route_name,
    t.departure_at,
    b.seat_count,
    b.total_amount,
    b.currency,
    b.status,
    b.created_at
FROM bookings AS b
JOIN trips AS t
    ON t.id = b.trip_id
JOIN routes AS r
    ON r.id = t.route_id
WHERE b.passenger_phone = '+251900000000'
ORDER BY b.created_at DESC;


-- 9. View bookings for a particular user
-- Replace the UUID with an actual users.id.
SELECT
    b.id AS booking_id,
    b.booking_reference,
    b.passenger_name,
    r.route_name,
    t.departure_at,
    b.seat_count,
    b.total_amount,
    b.currency,
    b.status
FROM bookings AS b
JOIN trips AS t
    ON t.id = b.trip_id
JOIN routes AS r
    ON r.id = t.route_id
WHERE b.user_id =
    '00000000-0000-0000-0000-000000000000'::UUID
ORDER BY b.created_at DESC;


-- 10. View payment history for a booking
-- Replace the booking UUID with an actual bookings.id.
SELECT
    p.id AS payment_id,
    p.booking_id,
    p.method,
    p.provider_name,
    p.merchant_reference,
    p.amount,
    p.currency,
    p.status,
    p.initiated_at,
    p.created_at
FROM payments AS p
WHERE p.booking_id =
    '00000000-0000-0000-0000-000000000000'::UUID
ORDER BY p.created_at DESC;


-- 11. Find successful payments
SELECT
    p.id AS payment_id,
    p.booking_id,
    p.user_id,
    p.method,
    p.amount,
    p.currency,
    p.status,
    p.created_at
FROM payments AS p
WHERE p.status = 'successful'
ORDER BY p.created_at DESC;


-- 12. View valid tickets for a booking
-- Replace the booking UUID with an actual bookings.id.
SELECT
    tk.id AS ticket_id,
    tk.ticket_number,
    tk.status,
    tk.issued_at,
    tk.expires_at,
    bs.seat_price,
    ts.seat_label
FROM tickets AS tk
JOIN booking_seats AS bs
    ON bs.id = tk.booking_seat_id
JOIN trip_seats AS ts
    ON ts.id = bs.trip_seat_id
WHERE tk.booking_id =
    '00000000-0000-0000-0000-000000000000'::UUID
  AND tk.status = 'valid'
ORDER BY ts.seat_label;


-- 13. Summarize bookings by status
SELECT
    status,
    COUNT(*) AS booking_count,
    COALESCE(SUM(total_amount), 0) AS total_booking_amount
FROM bookings
GROUP BY status
ORDER BY status;


-- 14. Summarize payment amounts by status
SELECT
    status,
    COUNT(*) AS payment_count,
    COALESCE(SUM(amount), 0) AS total_amount
FROM payments
GROUP BY status
ORDER BY status;


-- 15. List company vehicles and their status
SELECT
    c.company_name,
    v.registration_plate,
    v.fleet_number,
    v.make,
    v.model,
    v.vehicle_type,
    v.seat_capacity,
    v.status
FROM vehicles AS v
JOIN transport_companies AS c
    ON c.id = v.company_id
ORDER BY c.company_name, v.registration_plate;


-- 16. Display the ordered stops on a route
-- Replace the route UUID with an actual routes.id.
SELECT
    rs.stop_order,
    s.stop_name,
    s.city,
    rs.distance_from_origin_km,
    rs.arrival_offset_minutes,
    rs.departure_offset_minutes
FROM route_stops AS rs
JOIN stops AS s
    ON s.id = rs.stop_id
WHERE rs.route_id =
    '40000000-0000-0000-0000-000000000001'::UUID
ORDER BY rs.stop_order;


-- 17. Find nearby active stops using PostGIS
-- Example coordinates are approximate Addis Ababa coordinates.
-- ST_DWithin uses meters for geography values.
SELECT
    s.id,
    s.stop_name,
    s.city,
    ST_Distance(
        s.location,
        ST_SetSRID(
            ST_MakePoint(38.7578, 9.0192),
            4326
        )::geography
    ) AS distance_meters
FROM stops AS s
WHERE s.is_active = TRUE
  AND ST_DWithin(
      s.location,
      ST_SetSRID(
          ST_MakePoint(38.7578, 9.0192),
          4326
      )::geography,
      5000
  )
ORDER BY distance_meters;


-- 18. View unread notifications for a user
-- Replace the UUID with an actual users.id.
SELECT
    id,
    title,
    message,
    notification_type,
    created_at
FROM notifications
WHERE user_id =
    '00000000-0000-0000-0000-000000000000'::UUID
  AND status = 'unread'
ORDER BY created_at DESC;


-- 19. View unresolved support requests
SELECT
    sr.id,
    sr.subject,
    sr.message,
    sr.status,
    sr.priority,
    sr.created_at,
    u.full_name AS passenger_name,
    u.phone AS passenger_phone
FROM support_requests AS sr
JOIN users AS u
    ON u.id = sr.user_id
WHERE sr.status NOT IN ('resolved', 'closed')
ORDER BY
    CASE sr.priority
        WHEN 'urgent' THEN 1
        WHEN 'high' THEN 2
        WHEN 'medium' THEN 3
        ELSE 4
    END,
    sr.created_at;


-- 20. Basic database table row counts
-- Useful after loading development seed data.
SELECT 'transport_companies' AS table_name, COUNT(*) AS row_count
FROM transport_companies
UNION ALL
SELECT 'stops', COUNT(*) FROM stops
UNION ALL
SELECT 'vehicles', COUNT(*) FROM vehicles
UNION ALL
SELECT 'routes', COUNT(*) FROM routes
UNION ALL
SELECT 'route_stops', COUNT(*) FROM route_stops
UNION ALL
SELECT 'trips', COUNT(*) FROM trips
UNION ALL
SELECT 'trip_seats', COUNT(*) FROM trip_seats
UNION ALL
SELECT 'bookings', COUNT(*) FROM bookings
UNION ALL
SELECT 'payments', COUNT(*) FROM payments
UNION ALL
SELECT 'tickets', COUNT(*) FROM tickets
ORDER BY table_name;
