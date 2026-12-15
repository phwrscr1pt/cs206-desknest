-- Session B. Waits :wait seconds so A gets in first, then runs the same critical write.
-- Whether B is refused, and by which rule, is what each test is asking.
\set QUIET on
\timing off
SELECT pg_sleep(:wait);
SELECT 'B' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'begins' AS doing;
BEGIN;
WITH new_booking AS (
    INSERT INTO booking (space_id, member_id, starts_at, ends_at)
    VALUES (:space, :member, timestamptz :'starts', timestamptz :'ends')
    RETURNING booking_id, space_id, member_id, starts_at, ends_at)
INSERT INTO credit_transaction (company_id, booking_id, kind, delta)
SELECT m.company_id, nb.booking_id, 'booking',
       -(sp.credits_per_hour * extract(epoch FROM nb.ends_at - nb.starts_at) / 3600)::int
FROM new_booking nb JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NOT NULL;
SELECT 'B' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'its insert returned' AS doing;
COMMIT;
SELECT 'B' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'committed' AS doing;
