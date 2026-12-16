-- DeskNest live demo, part 3: ready answers if she asks during questions. Paste one block; each rolls back.
\set ON_ERROR_STOP off
\pset pager off

\echo '=== "What happens to the credits when a member cancels?" (booking from part 2)'
BEGIN;
SELECT credit_balance AS before FROM company WHERE company_id = 1;
UPDATE booking SET status = 'cancelled' WHERE space_id = 3 AND starts_at = '2026-12-18 14:00+07';
SELECT kind, delta FROM credit_transaction
 WHERE booking_id = (SELECT booking_id FROM booking WHERE space_id = 3 AND starts_at = '2026-12-18 14:00+07')
 ORDER BY credit_tx_id;
SELECT credit_balance AS after FROM company WHERE company_id = 1;
ROLLBACK;

\echo '=== "Can a booking run overnight?" 19:00 -> 07:00 next day'
BEGIN;
INSERT INTO booking (space_id, member_id, starts_at, ends_at) VALUES (3, 1, '2026-12-21 19:00+07', '2026-12-22 07:00+07');
ROLLBACK;

\echo '=== "Can a manager see another location?" manager of location 1'
BEGIN;
SET LOCAL ROLE desknest_manager;
SET LOCAL app.location_id = '1';
SELECT count(*) AS bookings_manager_of_location_1_sees FROM booking;
ROLLBACK;

\echo '=== "Show me the table and its rules"'
\d booking
