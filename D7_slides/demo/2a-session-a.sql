-- DeskNest live demo, part 2, LEFT terminal (session A). The D4 statement (D4_critical_write/critical-write.sql):
\pset pager off
-- the booking and its credit debit in one statement. Member 1 of Company 001 takes Room 8A for the defence,
-- Fri 18 Dec 14:00-15:00. The transaction stays OPEN: type COMMIT; only after session B is waiting.
\set space_id 3
\set member_id 1
\set starts_at '2026-12-18 14:00+07'
\set ends_at '2026-12-18 15:00+07'
BEGIN;
WITH new_booking AS (
    INSERT INTO booking (space_id, member_id, starts_at, ends_at)
    VALUES (:space_id, :member_id, :'starts_at', :'ends_at')
    RETURNING booking_id, space_id, member_id, starts_at, ends_at
)
INSERT INTO credit_transaction (company_id, booking_id, kind, delta)
SELECT m.company_id, nb.booking_id, 'booking',
       -(sp.credits_per_hour * extract(epoch FROM nb.ends_at - nb.starts_at) / 3600)::int
FROM new_booking nb JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NOT NULL;
\echo 'Session A: booked and charged, NOT committed yet. Now run session B on the right.'
