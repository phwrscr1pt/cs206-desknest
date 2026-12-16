-- DeskNest — D3 performance.  The plans behind indexes.sql, before and after.
--   psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/explain.sql > D3_data_queries/explain.out.txt
-- Plain SQL, no psql backslash commands, so it also runs pasted into DBeaver.
--
-- This script drops and recreates the two indexes from indexes.sql, so it leaves the database the
-- way it found it. Every query runs twice and the second run is the one to read: the first pays for
-- reading the pages off disk, which is a fact about the cache, not about the plan.
-- Parallel workers are off so the plans compare like with like.
-- Read Buffers as well as Execution Time. On a 128 MB cache holding the whole 3,840 kB booking
-- table, pages the index saves were already free to read, so the clock can stay still while the
-- work done falls by eight times. Buffers is the number that survives the table outgrowing the cache.

SET max_parallel_workers_per_gather = 0;

SELECT 'conditions' AS step, version() AS server;
SELECT 'conditions' AS step, current_setting('shared_buffers') AS shared_buffers,
       current_setting('work_mem') AS work_mem,
       current_setting('max_parallel_workers_per_gather') AS parallel_workers;
SELECT 'conditions' AS step, (SELECT count(*) FROM booking) AS booking_rows,
       (SELECT count(*) FROM access_event) AS access_event_rows,
       (SELECT count(*) FROM credit_transaction) AS credit_transaction_rows,
       pg_size_pretty(pg_relation_size('booking')) AS booking_size,
       pg_size_pretty(pg_relation_size('access_event')) AS access_event_size;

DROP INDEX IF EXISTS booking_space_time_confirmed;
DROP INDEX IF EXISTS credit_tx_spend_time;
DROP INDEX IF EXISTS access_event_member_loc_time;
ANALYZE booking; ANALYZE credit_transaction; ANALYZE access_event;

-- ===================================================================== Q3 before
SELECT 'Q3 utilisation per room per week, BEFORE the index (run 1 of 2)' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT s.name, (date_trunc('week', b.starts_at AT TIME ZONE l.timezone))::date AS week_monday,
       round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1) AS booked_h
FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room' AND l.city = 'Barcelona'
GROUP BY s.name, s.capacity, week_monday, l.closes_at, l.opens_at
ORDER BY s.capacity, week_monday;

SELECT 'Q3 BEFORE (run 2 of 2, this is the one to read)' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT s.name, (date_trunc('week', b.starts_at AT TIME ZONE l.timezone))::date AS week_monday,
       round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1) AS booked_h
FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room' AND l.city = 'Barcelona'
GROUP BY s.name, s.capacity, week_monday, l.closes_at, l.opens_at
ORDER BY s.capacity, week_monday;

-- ===================================================================== Q6 before
SELECT 'Q6 companies close to running out, BEFORE the index (run 1 of 2)' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
WITH spend AS (
  SELECT company_id, -sum(delta) / 30.0 AS per_day FROM credit_transaction
  WHERE kind IN ('booking', 'refund')
    AND created_at >= timestamptz '2026-12-15 00:00+07' - interval '30 days'
    AND created_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id)
SELECT c.name, c.credit_balance, round(s.per_day, 1) AS credits_per_day,
       round(c.credit_balance / s.per_day, 1) AS days_left
FROM company c JOIN spend s USING (company_id)
WHERE s.per_day > 0 AND c.credit_balance < 7 * s.per_day
ORDER BY days_left;

SELECT 'Q6 BEFORE (run 2 of 2, this is the one to read)' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
WITH spend AS (
  SELECT company_id, -sum(delta) / 30.0 AS per_day FROM credit_transaction
  WHERE kind IN ('booking', 'refund')
    AND created_at >= timestamptz '2026-12-15 00:00+07' - interval '30 days'
    AND created_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id)
SELECT c.name, c.credit_balance, round(s.per_day, 1) AS credits_per_day,
       round(c.credit_balance / s.per_day, 1) AS days_left
FROM company c JOIN spend s USING (company_id)
WHERE s.per_day > 0 AND c.credit_balance < 7 * s.per_day
ORDER BY days_left;

-- ===================================================================== the indexes
SELECT 'creating the two indexes from indexes.sql' AS step;
CREATE INDEX booking_space_time_confirmed ON booking (space_id, starts_at) INCLUDE (ends_at) WHERE status = 'confirmed';
CREATE INDEX credit_tx_spend_time ON credit_transaction (created_at) WHERE kind IN ('booking', 'refund');
ANALYZE booking; ANALYZE credit_transaction;
SELECT 'index sizes' AS step, indexname, pg_size_pretty(pg_relation_size(indexname::regclass)) AS size
FROM pg_indexes WHERE indexname IN ('booking_space_time_confirmed', 'credit_tx_spend_time') ORDER BY 2;

-- ===================================================================== Q3 after
SELECT 'Q3 AFTER the index (run 1 of 2)' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT s.name, (date_trunc('week', b.starts_at AT TIME ZONE l.timezone))::date AS week_monday,
       round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1) AS booked_h
FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room' AND l.city = 'Barcelona'
GROUP BY s.name, s.capacity, week_monday, l.closes_at, l.opens_at
ORDER BY s.capacity, week_monday;

SELECT 'Q3 AFTER (run 2 of 2, this is the one to read)' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT s.name, (date_trunc('week', b.starts_at AT TIME ZONE l.timezone))::date AS week_monday,
       round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1) AS booked_h
FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room' AND l.city = 'Barcelona'
GROUP BY s.name, s.capacity, week_monday, l.closes_at, l.opens_at
ORDER BY s.capacity, week_monday;

-- ===================================================================== Q6 after
SELECT 'Q6 AFTER the index (run 1 of 2)' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
WITH spend AS (
  SELECT company_id, -sum(delta) / 30.0 AS per_day FROM credit_transaction
  WHERE kind IN ('booking', 'refund')
    AND created_at >= timestamptz '2026-12-15 00:00+07' - interval '30 days'
    AND created_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id)
SELECT c.name, c.credit_balance, round(s.per_day, 1) AS credits_per_day,
       round(c.credit_balance / s.per_day, 1) AS days_left
FROM company c JOIN spend s USING (company_id)
WHERE s.per_day > 0 AND c.credit_balance < 7 * s.per_day
ORDER BY days_left;

SELECT 'Q6 AFTER (run 2 of 2, this is the one to read)' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
WITH spend AS (
  SELECT company_id, -sum(delta) / 30.0 AS per_day FROM credit_transaction
  WHERE kind IN ('booking', 'refund')
    AND created_at >= timestamptz '2026-12-15 00:00+07' - interval '30 days'
    AND created_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id)
SELECT c.name, c.credit_balance, round(s.per_day, 1) AS credits_per_day,
       round(c.credit_balance / s.per_day, 1) AS days_left
FROM company c JOIN spend s USING (company_id)
WHERE s.per_day > 0 AND c.credit_balance < 7 * s.per_day
ORDER BY days_left;

-- ===================================================================== Q1: with the two indexes present
-- Read this against the Q1 run above. No index was added for Q1 itself. What changes between the two
-- is only that Q3's covering index now exists, and the planner is free to prefer it.
SELECT 'Q1 free meeting rooms, with the two indexes present. No index was added for Q1 itself.' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT s.name, s.capacity
FROM space s JOIN location l USING (location_id)
WHERE l.name = 'BKK Sukhumvit' AND s.space_type = 'meeting_room' AND s.is_active
  AND NOT EXISTS (
    SELECT 1 FROM booking b
    WHERE b.space_id = s.space_id AND b.status = 'confirmed'
      AND tstzrange(b.starts_at, b.ends_at, '[)')
       && tstzrange(timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone,
                    timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone, '[)'))
ORDER BY s.capacity;

-- --------------------------------------------------------------------- Q1 without Q3's index
-- We wrote that Q1 needs no index because the EXCLUDE constraint already builds a GiST index on
-- (space_id, time range). The run above does not show that: with Q3's covering index present the
-- planner prefers it. So drop that index here, in the same session and the same cache, and run the
-- same query again. This is the only pair in this file that changes one thing and nothing else.
-- ANALYZE first, so neither plan is chosen on stale statistics.
ANALYZE booking;
SELECT 'Q1 again, with Q3''s covering index dropped: only the EXCLUDE constraint''s GiST is left' AS step;
DROP INDEX booking_space_time_confirmed;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT s.name, s.capacity
FROM space s JOIN location l USING (location_id)
WHERE l.name = 'BKK Sukhumvit' AND s.space_type = 'meeting_room' AND s.is_active
  AND NOT EXISTS (
    SELECT 1 FROM booking b
    WHERE b.space_id = s.space_id AND b.status = 'confirmed'
      AND tstzrange(b.starts_at, b.ends_at, '[)')
       && tstzrange(timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone,
                    timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone, '[)'))
ORDER BY s.capacity;

SELECT 'Q1 once more on the GiST, because the first run after a DROP pays for a cold index' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT s.name, s.capacity
FROM space s JOIN location l USING (location_id)
WHERE l.name = 'BKK Sukhumvit' AND s.space_type = 'meeting_room' AND s.is_active
  AND NOT EXISTS (
    SELECT 1 FROM booking b
    WHERE b.space_id = s.space_id AND b.status = 'confirmed'
      AND tstzrange(b.starts_at, b.ends_at, '[)')
       && tstzrange(timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone,
                    timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone, '[)'))
ORDER BY s.capacity;

SELECT 'putting Q3''s index back, so the database ends as indexes.sql leaves it' AS step;
CREATE INDEX booking_space_time_confirmed
  ON booking (space_id, starts_at) INCLUDE (ends_at) WHERE status = 'confirmed';

-- ===================================================================== Q4: the index we did not keep
SELECT 'Q4 members who booked but never checked in, with NO index on access_event' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT m.full_name, count(*) AS bookings_without_checkin
FROM booking b JOIN member m USING (member_id) JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND b.ends_at < timestamptz '2026-12-15 00:00+07'
  AND NOT EXISTS (
    SELECT 1 FROM access_event a
    WHERE a.member_id = b.member_id AND a.location_id = s.location_id
      AND a.occurred_at >= b.starts_at - interval '15 minutes' AND a.occurred_at < b.ends_at)
GROUP BY m.member_id, m.full_name
ORDER BY bookings_without_checkin DESC, m.member_id
LIMIT 5;

SELECT 'Q4 with the obvious index on access_event (member_id, location_id, occurred_at)' AS step;
CREATE INDEX access_event_member_loc_time ON access_event (member_id, location_id, occurred_at);
ANALYZE access_event;
SELECT 'that index costs' AS step, pg_size_pretty(pg_relation_size('access_event_member_loc_time')) AS size;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT m.full_name, count(*) AS bookings_without_checkin
FROM booking b JOIN member m USING (member_id) JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND b.ends_at < timestamptz '2026-12-15 00:00+07'
  AND NOT EXISTS (
    SELECT 1 FROM access_event a
    WHERE a.member_id = b.member_id AND a.location_id = s.location_id
      AND a.occurred_at >= b.starts_at - interval '15 minutes' AND a.occurred_at < b.ends_at)
GROUP BY m.member_id, m.full_name
ORDER BY bookings_without_checkin DESC, m.member_id
LIMIT 5;

SELECT 'Q4 scoped to one location and one week, WITH that index: here the planner does take it' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT m.full_name, count(*) AS bookings_without_checkin
FROM booking b JOIN member m USING (member_id) JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND s.location_id = 3
  AND b.starts_at >= timestamptz '2026-12-07 00:00+01' AND b.ends_at < timestamptz '2026-12-14 00:00+01'
  AND NOT EXISTS (
    SELECT 1 FROM access_event a
    WHERE a.member_id = b.member_id AND a.location_id = s.location_id
      AND a.occurred_at >= b.starts_at - interval '15 minutes' AND a.occurred_at < b.ends_at)
GROUP BY m.member_id, m.full_name
ORDER BY bookings_without_checkin DESC, m.member_id
LIMIT 5;

DROP INDEX access_event_member_loc_time;
SELECT 'Q4 scoped the same way, WITHOUT the index' AS step;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT m.full_name, count(*) AS bookings_without_checkin
FROM booking b JOIN member m USING (member_id) JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND s.location_id = 3
  AND b.starts_at >= timestamptz '2026-12-07 00:00+01' AND b.ends_at < timestamptz '2026-12-14 00:00+01'
  AND NOT EXISTS (
    SELECT 1 FROM access_event a
    WHERE a.member_id = b.member_id AND a.location_id = s.location_id
      AND a.occurred_at >= b.starts_at - interval '15 minutes' AND a.occurred_at < b.ends_at)
GROUP BY m.member_id, m.full_name
ORDER BY bookings_without_checkin DESC, m.member_id
LIMIT 5;

SELECT 'done. The database is left with the two indexes from indexes.sql and nothing else added.' AS step;
