-- One session. The room is free but Acme has only 20 credits and this booking costs 30.
-- If the booking were committed on its own, the room would be held by a booking nobody paid
-- for, and the balance would have to be fixed by hand. Inside one statement it cannot happen:
-- the CHECK on company.credit_balance fails, and the booking goes with it.
BEGIN;
WITH new_booking AS (
    INSERT INTO booking (space_id, member_id, starts_at, ends_at)
    VALUES (1, 1, timestamptz '2026-12-18 09:00+07', timestamptz '2026-12-18 12:00+07')
    RETURNING booking_id, space_id, member_id, starts_at, ends_at)
INSERT INTO credit_transaction (company_id, booking_id, kind, delta)
SELECT m.company_id, nb.booking_id, 'booking',
       -(sp.credits_per_hour * extract(epoch FROM nb.ends_at - nb.starts_at) / 3600)::int
FROM new_booking nb JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NOT NULL;
COMMIT;
