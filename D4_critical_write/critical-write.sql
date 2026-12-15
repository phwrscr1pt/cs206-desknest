-- D4  The critical write, case 7: "a meeting room is never double-booked, and company
--     credits never go negative."
--
-- Both halves are one operation, because a booking that holds a room without paying for it is
-- the same bug as a booking that is paid for twice. So the room and the credits move together
-- or not at all.
--
-- This file is the operation. two-session-test.sql runs it from two sessions at once.
--
-- It is ONE statement. The data-modifying CTE inserts the booking and hands its booking_id to
-- the INSERT that charges the company, so there is no window between them where another
-- session could see a booking with no debit. BEGIN and COMMIT are still written around it,
-- because the application sends it that way and because that is what makes the rollback in
-- test 3 visible.
--
-- Nothing here locks anything by hand. Session 5: if the database can check a rule, the
-- database checks it and the application does not.
--   * the room     -> booking_no_overlap, the EXCLUDE constraint in D2-schema.sql
--   * the credits  -> company's CHECK (credit_balance >= 0), moved by trigger credit_tx_apply
-- A SELECT ... FOR UPDATE would add a second way to be wrong without adding a guarantee.
--
-- :space_id, :member_id, :starts_at and :ends_at are the four values the app supplies.

BEGIN;

WITH new_booking AS (
    INSERT INTO booking (space_id, member_id, starts_at, ends_at)
    VALUES (:space_id, :member_id, :starts_at, :ends_at)
    RETURNING booking_id, space_id, member_id, starts_at, ends_at
)
INSERT INTO credit_transaction (company_id, booking_id, kind, delta)
SELECT m.company_id, nb.booking_id, 'booking',
       -(sp.credits_per_hour * extract(epoch FROM nb.ends_at - nb.starts_at) / 3600)::int
FROM new_booking nb
JOIN member m  USING (member_id)
JOIN space  sp USING (space_id)
WHERE m.company_id IS NOT NULL;   -- an individual member pays by card, so there is no debit

COMMIT;
