-- Session A. Runs the critical write, then holds its transaction open for :hold seconds so
-- session B meets it mid-flight. The runner supplies :space, :member, :starts, :ends, :hold.
\set QUIET on
\timing off
SELECT 'A' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'begins' AS doing;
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
SELECT 'A' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'wrote the booking, transaction still open' AS doing;
SELECT pg_sleep(:hold);
COMMIT;
SELECT 'A' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'committed' AS doing;
