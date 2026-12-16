-- DeskNest live demo, part 2, RIGHT terminal (session B). Member 3, same company, presses Book on the same room,
\pset pager off
-- same hour. It waits for A. When A commits, B fails, and its debit is rolled back with it.
\set space_id 3
\set member_id 3
\set starts_at '2026-12-18 14:00+07'
\set ends_at '2026-12-18 15:00+07'
\echo 'Session B: asking for Room 8A 14:00-15:00 too ...'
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
COMMIT;
