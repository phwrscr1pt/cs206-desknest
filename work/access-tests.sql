-- DeskNest — access tests: does each role see and do what D2-access.md says, and nothing more?
-- Run on the seeded database, as its owner, after D2-access.sql:
--   psql -d desknest -q -v ON_ERROR_STOP=1 -f D2_schema/D2-schema.sql -f D3_data_queries/seed.sql \
--        -f D2_schema/D2-access.sql -f work/access-tests.sql
-- Every test prints PASS, or stops the run with FAIL. A test that expects a refusal checks the exact
-- error class (42501 = insufficient_privilege, which is also what a broken row policy raises).
-- Every test runs inside a transaction that is rolled back: the data is the same afterwards.
-- Numbers to compare against are counted first, as the owner, who sees every row.

\pset tuples_only on
\pset format unaligned

-- =====================================================================  fixtures (from the seed)
-- m1: a member of company 296 (c1), with bookings at several locations · m2: a member of company 99
-- loc1: BKK Sukhumvit · loc2: SG Tanjong Pagar · room1: BKK Room 4A, 8 credits an hour · room2: SG Room 4A
-- The slot is one no seeded booking touches (the seed ends on 2026-12-20): two hours, so 16 credits.
-- (psql's \set joins everything after the name into the value, so no comment can follow one.)
\set m1 2958
\set m2 985
\set c1 296
\set loc1 1
\set loc2 2
\set room1 1
\set room2 21
\set slot_start '''2030-01-07 10:00+07'''
\set slot_end '''2030-01-07 12:00+07'''

-- =====================================================================  test helpers
CREATE SCHEMA access_test;
GRANT USAGE ON SCHEMA access_test TO PUBLIC;     -- the helpers run as whichever role is testing

CREATE FUNCTION access_test.ok(label text, passed boolean, detail text) RETURNS text
LANGUAGE plpgsql AS $$
BEGIN
  IF passed IS NOT TRUE THEN RAISE EXCEPTION 'FAIL %: %', label, detail; END IF;
  RETURN 'PASS ' || label || ': ' || detail;
END $$;

-- Runs stmt as the current role and passes only if it fails with exactly the error class want.
CREATE FUNCTION access_test.refused(label text, stmt text, want text) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE got text := 'no error'; msg text := 'it was allowed';
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    got := SQLSTATE; msg := SQLERRM;
  END;
  IF got = want THEN RETURN 'PASS ' || label || ': refused, ' || msg; END IF;
  RAISE EXCEPTION 'FAIL %: expected error %, got % (%)', label, want, got, msg;
END $$;

-- =====================================================================  expected numbers, as the owner
SELECT count(*) AS all_bookings       FROM booking \gset
SELECT count(*) AS confirmed_bookings FROM booking WHERE status = 'confirmed' \gset
SELECT count(*) AS m1_bookings        FROM booking WHERE member_id = :m1 \gset
SELECT count(*) AS loc1_bookings FROM booking b JOIN space s USING (space_id) WHERE s.location_id = :loc1 \gset
SELECT count(*) AS loc2_bookings FROM booking b JOIN space s USING (space_id) WHERE s.location_id = :loc2 \gset
SELECT count(DISTINCT b.member_id) AS loc1_members
  FROM booking b JOIN space s USING (space_id) WHERE s.location_id = :loc1 \gset
SELECT count(*) AS loc1_events  FROM access_event WHERE location_id = :loc1 \gset
SELECT count(*) AS c1_members   FROM member WHERE company_id = :c1 \gset
SELECT count(*) AS c1_ledger    FROM credit_transaction WHERE company_id = :c1 \gset
SELECT credit_balance AS c1_balance FROM company WHERE company_id = :c1 \gset
SELECT count(*) AS all_payments FROM payment \gset
SELECT count(*) AS all_members  FROM member \gset

\echo '--- A. Nobody logged in: fail closed'
BEGIN;
SET LOCAL ROLE desknest_member;
SELECT access_test.ok('A1', count(*) = 0,
       'member role with no app.member_id sees ' || count(*) || ' of ' || :all_bookings || ' bookings') FROM booking;
SELECT access_test.refused('A2', $$SELECT book_space(1, '2030-01-07 10:00+07', '2030-01-07 12:00+07')$$, '42501');
ROLLBACK;

BEGIN;                                           -- a login set in an earlier transaction ...
SET LOCAL app.member_id = :'m1';
COMMIT;
BEGIN;                                           -- ... reads '' afterwards, which must not become a member
SET LOCAL ROLE desknest_member;
SELECT access_test.ok('A3', count(*) = 0,
       'after the last login''s transaction ended the setting reads ''' || current_setting('app.member_id', true)
       || ''' and ' || count(*) || ' bookings are visible') FROM booking;
ROLLBACK;

BEGIN;
SET LOCAL ROLE desknest_manager;
SELECT access_test.ok('A4', count(*) = 0, 'manager role with no app.location_id sees ' || count(*) || ' bookings') FROM booking;
ROLLBACK;

\echo '--- B. A member (desknest_member)'
BEGIN;
SET LOCAL ROLE desknest_member;
SET LOCAL app.member_id = :'m1';
SELECT access_test.ok('B1', count(*) = :m1_bookings AND count(DISTINCT member_id) = 1,
       'member ' || :m1 || ' sees ' || count(*) || ' bookings, all their own (owner counts ' || :m1_bookings || ')') FROM booking;
SELECT access_test.ok('B2', count(*) = 1, 'sees ' || count(*) || ' row of member, their own') FROM member;
SELECT access_test.ok('B3', count(*) = 0,
       'asking for member ' || :m2 || '''s email returns ' || count(*) || ' rows') FROM member WHERE member_id = :m2;
SELECT access_test.ok('B4', count(*) = :confirmed_bookings,
       'space_busy shows all ' || count(*) || ' confirmed bookings, as space and times only') FROM space_busy;
SELECT access_test.refused('B5', 'SELECT member_id FROM space_busy LIMIT 1', '42703');   -- the column is not there
SELECT access_test.refused('B6',
       $$INSERT INTO credit_transaction (company_id, kind, delta) VALUES (296, 'top_up', 1000)$$, '42501');
SELECT access_test.refused('B7',
       $$INSERT INTO booking (space_id, member_id, starts_at, ends_at) VALUES (1, 2958, '2030-01-07 10:00+07', '2030-01-07 12:00+07')$$, '42501');
SELECT access_test.refused('B8',
       $$UPDATE booking SET starts_at = starts_at + interval '1 hour' WHERE member_id = 2958$$, '42501');
SELECT access_test.refused('B9', 'SELECT count(*) FROM access_event', '42501');
SELECT access_test.refused('B10', 'SELECT count(*) FROM payment', '42501');

-- book through the critical write, then check the result as the owner
SELECT book_space(:room1, :slot_start, :slot_end) AS new_booking \gset
RESET ROLE;
SELECT access_test.ok('B11', count(*) = 1,
       'book_space made booking ' || :new_booking || ' for member ' || min(member_id) || ', the logged-in one')
  FROM booking WHERE booking_id = :new_booking AND member_id = :m1;
SELECT access_test.ok('B12', min(ct.delta) = -16 AND min(c.credit_balance) = :c1_balance - 16,
       'its debit is ' || min(ct.delta) || ' credits (8 an hour x 2 h, priced from the space row), balance '
       || :c1_balance || ' -> ' || min(c.credit_balance))
  FROM credit_transaction ct JOIN company c USING (company_id)
  WHERE ct.booking_id = :new_booking AND ct.kind = 'booking';

SET LOCAL ROLE desknest_member;
SELECT access_test.refused('B13', $$SELECT book_space(1, '2030-01-07 11:00+07', '2030-01-07 13:00+07')$$, '23P01');

SET LOCAL app.member_id = :'m2';               -- someone else tries to cancel it
WITH u AS (UPDATE booking SET status = 'cancelled' WHERE booking_id = :new_booking RETURNING 1)
SELECT access_test.ok('B14', count(*) = 0, 'member ' || :m2 || ' cancelling member ' || :m1 || '''s booking changes ' || count(*) || ' rows') FROM u;
SET LOCAL app.member_id = :'m1';               -- the owner of the booking cancels it
WITH u AS (UPDATE booking SET status = 'cancelled' WHERE booking_id = :new_booking RETURNING 1)
SELECT access_test.ok('B15', count(*) = 1, 'member ' || :m1 || ' cancelling their own future booking changes ' || count(*) || ' row') FROM u;
WITH u AS (UPDATE booking SET status = 'confirmed' WHERE booking_id = :new_booking RETURNING 1)
SELECT access_test.ok('B16', count(*) = 0, 'bringing the cancelled booking back changes ' || count(*) || ' rows') FROM u;
RESET ROLE;                                     -- the member may not write the ledger, yet the cancel refunded
SELECT access_test.ok('B17', count(*) = 1 AND min(ct.delta) = 16 AND min(c.credit_balance) = :c1_balance,
       'cancelling as the member wrote a refund of ' || min(ct.delta) || ' credits, balance back to ' || min(c.credit_balance))
  FROM credit_transaction ct JOIN company c USING (company_id)
  WHERE ct.booking_id = :new_booking AND ct.kind = 'refund';
ROLLBACK;

\echo '--- C. A company admin (desknest_company_admin)'
BEGIN;
SET LOCAL ROLE desknest_company_admin;
SET LOCAL app.company_id = :'c1';
SELECT access_test.ok('C1', count(*) = 1 AND min(credit_balance) = :c1_balance,
       'sees ' || count(*) || ' company, their own, balance ' || min(credit_balance)) FROM company;
SELECT access_test.ok('C2', count(*) = :c1_ledger,
       'sees ' || count(*) || ' ledger rows, their company''s (owner counts ' || :c1_ledger || ')') FROM credit_transaction;
SELECT access_test.ok('C3', count(*) = :c1_members AND count(*) FILTER (WHERE company_id <> :c1) = 0,
       'sees ' || count(*) || ' members, all their own staff') FROM member;
SELECT access_test.refused('C4',
       $$INSERT INTO credit_transaction (company_id, kind, delta) VALUES (296, 'top_up', 1000)$$, '42501');
SELECT access_test.refused('C5', 'UPDATE company SET credit_balance = 99999', '42501');
SELECT access_test.refused('C6', 'SELECT count(*) FROM booking', '42501');
ROLLBACK;

\echo '--- D. A location manager (desknest_manager): the same query, a different location, different rows'
BEGIN;
SET LOCAL ROLE desknest_manager;
SET LOCAL app.location_id = :'loc1';
SELECT access_test.ok('D1', count(*) = :loc1_bookings AND min(s.location_id) = :loc1 AND max(s.location_id) = :loc1,
       'location ' || :loc1 || ': ' || count(*) || ' bookings, locations ' || min(s.location_id) || '..' || max(s.location_id))
  FROM booking b JOIN space s USING (space_id);
SET LOCAL app.location_id = :'loc2';
SELECT access_test.ok('D2', count(*) = :loc2_bookings AND min(s.location_id) = :loc2 AND max(s.location_id) = :loc2,
       'location ' || :loc2 || ': ' || count(*) || ' bookings, locations ' || min(s.location_id) || '..' || max(s.location_id))
  FROM booking b JOIN space s USING (space_id);
SET LOCAL app.location_id = :'loc1';
SELECT access_test.ok('D3', count(member_id) = :loc1_members,
       'sees ' || count(member_id) || ' of ' || :all_members || ' members: those who booked here') FROM member;
SELECT access_test.refused('D4', 'SELECT email FROM member LIMIT 1', '42501');
SELECT access_test.ok('D5', count(*) = :loc1_events,
       'sees ' || count(*) || ' door and Wi-Fi events, this location''s') FROM access_event;
WITH u AS (UPDATE space SET price_per_hour = price_per_hour + 1 WHERE space_id = :room1 RETURNING 1)
SELECT access_test.ok('D6', count(*) = 1, 'changing a price at their own location changes ' || count(*) || ' row') FROM u;
WITH u AS (UPDATE space SET price_per_hour = price_per_hour + 1 WHERE space_id = :room2 RETURNING 1)
SELECT access_test.ok('D7', count(*) = 0, 'changing a price at location ' || :loc2 || ' changes ' || count(*) || ' rows') FROM u;
SELECT access_test.refused('D8',
       $$INSERT INTO space (location_id, name, space_type, capacity, credits_per_hour, price_per_hour) VALUES (2, 'Room X', 'meeting_room', 4, 8, 500)$$, '42501');
SELECT access_test.refused('D9', 'SELECT count(*) FROM payment', '42501');
ROLLBACK;

\echo '--- E. Finance (desknest_finance)'
BEGIN;
SET LOCAL ROLE desknest_finance;
SELECT access_test.ok('E1', count(*) = :all_payments, 'sees all ' || count(*) || ' payments') FROM payment;
SELECT access_test.ok('E2', count(*) = :all_bookings, 'sees all ' || count(*) || ' bookings, which Q5 needs for card payments') FROM booking;
SELECT access_test.refused('E3', 'SELECT count(*) FROM member', '42501');
SELECT access_test.refused('E4',
       $$INSERT INTO payment (kind, company_id, location_id, amount_local) VALUES ('top_up', 296, 1, 100)$$, '42501');
SELECT access_test.refused('E5', 'UPDATE company SET credit_balance = 0', '42501');
ROLLBACK;

\echo '--- F. The door and Wi-Fi system (desknest_door)'
BEGIN;
SET LOCAL ROLE desknest_door;
INSERT INTO access_event (member_id, location_id, space_id, source, occurred_at)
  VALUES (:m1, :loc1, NULL, 'door', '2030-01-07 09:55+07');
\echo 'PASS F1: the door system writes an event'
SELECT access_test.refused('F2', 'SELECT count(*) FROM access_event', '42501');
SELECT access_test.refused('F3',
       $$INSERT INTO access_event (member_id, location_id, source, occurred_at) VALUES (2958, 1, 'door', now()) RETURNING access_event_id$$, '42501');
SELECT access_test.refused('F4', 'SELECT count(*) FROM member', '42501');
ROLLBACK;

SET client_min_messages = warning;      -- no notice for each helper dropped
DROP SCHEMA access_test CASCADE;
\echo 'all access tests passed'
