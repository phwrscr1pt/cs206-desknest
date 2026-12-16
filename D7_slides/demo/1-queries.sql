-- DeskNest live demo, part 1: the data answers, and the database refuses (about 3 minutes).
\pset pager off
-- In psql:  \i D7_slides/demo/1-queries.sql   (or paste one block at a time)
\set ON_ERROR_STOP off
\pset footer off

\echo '=== 1. Real-sized data: 91 days of bookings, built from empty in seconds'
SELECT count(*) AS bookings, min(starts_at)::date AS first_day, max(starts_at)::date AS last_day FROM booking;

\echo '=== 2. Q1, for a member: free meeting rooms at BKK Sukhumvit, Thu 17 Dec 10:00-12:00'
SELECT s.name AS room, s.capacity
FROM space s JOIN location l USING (location_id)
WHERE l.name = 'BKK Sukhumvit' AND s.space_type = 'meeting_room' AND s.is_active
  AND NOT EXISTS (SELECT 1 FROM booking b
                  WHERE b.space_id = s.space_id AND b.status = 'confirmed'
                    AND tstzrange(b.starts_at, b.ends_at, '[)') && tstzrange(
                          timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone,
                          timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone, '[)'))
ORDER BY s.capacity, s.name;

\echo '=== 3. Seven invariants: every one must be 0'
-- The first statement of D3_data_queries/checks.sql, copied as it stood on 16 Dec (re-copy if that file changes).
SELECT 'balance <> ledger sum' AS invariant, count(*) AS rows FROM company c
  WHERE c.credit_balance <> (SELECT COALESCE(sum(delta),0) FROM credit_transaction ct WHERE ct.company_id = c.company_id)
UNION ALL SELECT 'company credit below zero', count(*) FROM company WHERE credit_balance < 0
UNION ALL SELECT 'booking outside opening hours', count(*)
  FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
  WHERE (b.starts_at AT TIME ZONE l.timezone)::date <> (b.ends_at AT TIME ZONE l.timezone)::date   -- overnight
     OR (b.starts_at AT TIME ZONE l.timezone)::time < l.opens_at
     OR (b.ends_at   AT TIME ZONE l.timezone)::time > l.closes_at
UNION ALL SELECT 'two confirmed bookings overlap', count(*)
  FROM booking a JOIN booking b ON a.space_id = b.space_id AND a.booking_id < b.booking_id
   AND a.status = 'confirmed' AND b.status = 'confirmed'
   AND tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(b.starts_at, b.ends_at, '[)')
UNION ALL SELECT 'booking on an inactive space', count(*)
  FROM booking b JOIN space s USING (space_id) WHERE NOT s.is_active
UNION ALL SELECT 'payment with no rate on or before its day', count(*)
  FROM payment p LEFT JOIN booking b ON b.booking_id = p.booking_id LEFT JOIN space sp ON sp.space_id = b.space_id
  JOIN location l ON l.location_id = COALESCE(p.location_id, sp.location_id)
  WHERE NOT EXISTS (SELECT 1 FROM exchange_rate x WHERE x.currency_code = l.currency_code
                      AND x.rate_date <= (p.paid_at AT TIME ZONE l.timezone)::date)
UNION ALL SELECT 'access event at the wrong location for its space', count(*)
  FROM access_event e JOIN space s ON s.space_id = e.space_id WHERE s.location_id <> e.location_id;

\echo '=== 4. The database refuses, whoever writes (each try is rolled back)'
\echo '--- a booking at 03:00 (every location opens 08:00-20:00)'
BEGIN;
INSERT INTO booking (space_id, member_id, starts_at, ends_at) VALUES (3, 1, '2026-12-18 03:00+07', '2026-12-18 04:00+07');
ROLLBACK;
\echo '--- the same room twice at once'
BEGIN;
INSERT INTO booking (space_id, member_id, starts_at, ends_at)
  SELECT space_id, 1, starts_at, ends_at FROM booking WHERE space_id = 3 AND status = 'confirmed' LIMIT 1;
ROLLBACK;

\echo '=== 5. Row-level security: a member sees only their own bookings'
SELECT count(*) AS bookings_the_owner_sees FROM booking;
BEGIN;
SET LOCAL ROLE desknest_member;
SET LOCAL app.member_id = '2958';
SELECT count(*) AS bookings_member_2958_sees FROM booking;
SELECT count(*) AS member_rows_they_see FROM member;
ROLLBACK;
