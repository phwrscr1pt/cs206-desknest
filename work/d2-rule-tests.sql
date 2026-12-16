-- DeskNest — D2 rule tests. Run after D2-schema.sql on an empty database:
--   psql -v ON_ERROR_STOP=1 -f D2_schema/D2-schema.sql -f work/d2-rule-tests.sql
-- Every test prints PASS, or stops the run with an error. A test that expects a rejection
-- catches exactly that error class; any other outcome (accepted, or a different error) fails.
-- Bookings get fixed ids (1, 2, 3): a rejected INSERT still uses up a sequence value.

INSERT INTO currency VALUES ('THB', 'Thai baht'), ('SGD', 'Singapore dollar'), ('EUR', 'Euro'), ('USD', 'US dollar');
INSERT INTO location (name, city, country_code, currency_code, timezone, opens_at, closes_at) VALUES
  ('BKK Sukhumvit',    'Bangkok',   'TH', 'THB', 'Asia/Bangkok',   '08:00', '20:00'),
  ('SG Tanjong Pagar', 'Singapore', 'SG', 'SGD', 'Asia/Singapore', '08:00', '20:00');
INSERT INTO space (location_id, name, space_type, capacity, credits_per_hour, price_per_hour) VALUES
  (1, 'Room A', 'meeting_room', 6, 10, 900);
INSERT INTO company (name) VALUES ('Acme');
INSERT INTO member (company_id, email, full_name, home_location_id) VALUES (1, 'a@acme.example', 'Ann', 1);
INSERT INTO credit_transaction (company_id, kind, delta) VALUES (1, 'plan_grant', 15);   -- the trigger sets the balance to 15
INSERT INTO booking (booking_id, space_id, member_id, starts_at, ends_at)
  VALUES (1, 1, 1, '2026-12-15 10:00+07', '2026-12-15 11:00+07');
SELECT setval('booking_booking_id_seq', 100);   -- inserts without an id start at 101

\echo '--- the critical rules'
DO $$ BEGIN
  INSERT INTO booking (space_id, member_id, starts_at, ends_at) VALUES (1, 1, '2026-12-15 10:30+07', '2026-12-15 11:30+07');
  RAISE EXCEPTION 'FAIL 1: an overlapping booking was accepted';
EXCEPTION WHEN exclusion_violation THEN RAISE NOTICE 'PASS 1: 10:30-11:30 over 10:00-11:00, same room -> rejected';
END $$;

INSERT INTO booking (booking_id, space_id, member_id, starts_at, ends_at)
  VALUES (2, 1, 1, '2026-12-15 11:00+07', '2026-12-15 12:00+07');
\echo 'PASS 2: 11:00-12:00 right after 10:00-11:00 -> accepted (the end is excluded)'

UPDATE booking SET status = 'cancelled' WHERE booking_id = 1;
INSERT INTO booking (booking_id, space_id, member_id, starts_at, ends_at)
  VALUES (3, 1, 1, '2026-12-15 10:00+07', '2026-12-15 11:00+07');
\echo 'PASS 3: the same slot again after booking 1 was cancelled -> accepted'

DO $$ BEGIN
  UPDATE booking SET status = 'confirmed' WHERE booking_id = 1;
  RAISE EXCEPTION 'FAIL 4: a cancelled booking came back over a live one';
EXCEPTION WHEN exclusion_violation THEN RAISE NOTICE 'PASS 4: re-confirming cancelled booking 1 over booking 3 -> rejected';
END $$;

DO $$ BEGIN
  INSERT INTO credit_transaction (company_id, booking_id, kind, delta) VALUES (1, 3, 'booking', -20);
  RAISE EXCEPTION 'FAIL 5: credits went negative';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 5: a debit of 20 with 15 credits -> rejected, the ledger row rolled back with it';
END $$;
DO $$ BEGIN
  IF (SELECT credit_balance FROM company WHERE company_id = 1) <> 15
     OR EXISTS (SELECT 1 FROM credit_transaction WHERE booking_id = 3) THEN
    RAISE EXCEPTION 'FAIL 5b: a half-done debit was left behind';
  END IF;
  RAISE NOTICE 'PASS 5b: balance still 15 and no debit row for booking 3';
END $$;

\echo '--- shapes of rows'
DO $$ BEGIN
  INSERT INTO booking (space_id, member_id, starts_at, ends_at) VALUES (1, 1, '2026-12-16 11:00+07', '2026-12-16 10:00+07');
  RAISE EXCEPTION 'FAIL 6';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 6: a booking that ends before it starts -> rejected';
END $$;

DO $$ BEGIN
  INSERT INTO booking (space_id, member_id, starts_at, ends_at) VALUES (1, 1, '2026-12-16 07:00+07', '2026-12-16 20:00+07');
  RAISE EXCEPTION 'FAIL 7';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 7: a 13-hour booking -> rejected';
END $$;

DO $$ BEGIN
  UPDATE booking SET status = 'no_show' WHERE booking_id = 2;
  RAISE EXCEPTION 'FAIL 8';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 8: status no_show (derived, not stored) -> rejected';
END $$;

DO $$ BEGIN
  INSERT INTO space (location_id, name, space_type, capacity, credits_per_hour, price_per_hour) VALUES (1, 'Desk 9', 'hot_desk', 4, 2, 120);
  RAISE EXCEPTION 'FAIL 9';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 9: a desk with capacity 4 -> rejected';
END $$;

DO $$ BEGIN
  INSERT INTO location (name, city, country_code, currency_code, timezone, opens_at, closes_at) VALUES ('X', 'X', 'XX', 'XXX', 'UTC', '08:00', '20:00');
  RAISE EXCEPTION 'FAIL 10';
EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'PASS 10: a location in an unknown currency XXX -> rejected';
END $$;

\echo '--- doors and Wi-Fi'
DO $$ BEGIN
  INSERT INTO access_event (member_id, location_id, space_id, source, occurred_at) VALUES (1, 2, 1, 'door', now());
  RAISE EXCEPTION 'FAIL 11';
EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'PASS 11: Room A (Bangkok) logged at Singapore -> rejected';
END $$;

INSERT INTO access_event (member_id, location_id, space_id, source, occurred_at) VALUES
  (1, 1, 1,    'door', now()),
  (1, 2, NULL, 'wifi', now());
\echo 'PASS 12: Room A at Bangkok, and Wi-Fi at Singapore with no room -> accepted'

\echo '--- credits ledger'
INSERT INTO credit_transaction (company_id, booking_id, kind, delta) VALUES (1, 2, 'booking', -10);
\echo 'PASS 13: a debit of 10 for booking 2 -> accepted'

DO $$ BEGIN
  INSERT INTO credit_transaction (company_id, booking_id, kind, delta) VALUES (1, 2, 'booking', -10);
  RAISE EXCEPTION 'FAIL 14';
EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'PASS 14: a second debit for booking 2 -> rejected';
END $$;

DO $$ BEGIN
  INSERT INTO credit_transaction (company_id, booking_id, kind, delta) VALUES (1, 3, 'booking', 10);
  RAISE EXCEPTION 'FAIL 15';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 15: a booking "debit" of +10 -> rejected';
END $$;

DO $$ BEGIN
  INSERT INTO credit_transaction (company_id, kind, delta) VALUES (1, 'top_up', -5);
  RAISE EXCEPTION 'FAIL 16';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 16: a top-up of -5 -> rejected';
END $$;

\echo '--- money'
INSERT INTO payment (kind, booking_id, amount_local) VALUES ('booking', 3, 900);
\echo 'PASS 17: a card payment for booking 3 -> accepted'

DO $$ BEGIN
  INSERT INTO payment (kind, booking_id, location_id, amount_local) VALUES ('booking', 2, 1, 900);
  RAISE EXCEPTION 'FAIL 18';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 18: a booking payment that also names a location -> rejected';
END $$;

DO $$ BEGIN
  INSERT INTO payment (kind, booking_id, amount_local) VALUES ('booking', 3, 900);
  RAISE EXCEPTION 'FAIL 19';
EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'PASS 19: a second card payment for booking 3 -> rejected';
END $$;

DO $$ BEGIN
  INSERT INTO payment (kind, company_id, amount_local) VALUES ('top_up', 1, 5000);
  RAISE EXCEPTION 'FAIL 20';
EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 20: a top-up with no location -> rejected';
END $$;

\echo '--- the trigger'
DO $$ BEGIN
  IF (SELECT credit_balance FROM company WHERE company_id = 1)
     <> (SELECT sum(delta) FROM credit_transaction WHERE company_id = 1) THEN
    RAISE EXCEPTION 'FAIL 21: balance and ledger disagree';
  END IF;
  RAISE NOTICE 'PASS 21: balance % = SUM(ledger)', (SELECT credit_balance FROM company WHERE company_id = 1);
END $$;

DO $$ BEGIN
  UPDATE credit_transaction SET delta = -1 WHERE booking_id = 2;
  RAISE EXCEPTION 'FAIL 22';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  RAISE NOTICE 'PASS 22: editing a ledger row -> rejected (append-only)';
END $$;

DO $$ BEGIN
  DELETE FROM credit_transaction WHERE booking_id = 2;
  RAISE EXCEPTION 'FAIL 23';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  RAISE NOTICE 'PASS 23: deleting a ledger row -> rejected (append-only)';
END $$;

\echo '--- opening hours (08:00-20:00 Bangkok) and retired spaces'
DO $$ BEGIN
  INSERT INTO booking (space_id, member_id, starts_at, ends_at) VALUES (1, 1, '2026-12-17 03:00+07', '2026-12-17 04:00+07');
  RAISE EXCEPTION 'FAIL 24: a 03:00 booking was accepted';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM NOT LIKE '%opening hours%' THEN RAISE; END IF;
  RAISE NOTICE 'PASS 24: 03:00-04:00 -> rejected (before opening)';
END $$;

DO $$ BEGIN
  INSERT INTO booking (space_id, member_id, starts_at, ends_at) VALUES (1, 1, '2026-12-17 19:00+07', '2026-12-18 07:00+07');
  RAISE EXCEPTION 'FAIL 25: an overnight booking was accepted';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM NOT LIKE '%opening hours%' THEN RAISE; END IF;
  RAISE NOTICE 'PASS 25: 19:00 -> 07:00 next day -> rejected (both times are inside 08:00-20:00, the days differ)';
END $$;

INSERT INTO booking (booking_id, space_id, member_id, starts_at, ends_at) VALUES
  (4, 1, 1, '2026-12-17 08:00+07', '2026-12-17 09:00+07'),
  (5, 1, 1, '2026-12-17 19:00+07', '2026-12-17 20:00+07');
\echo 'PASS 26: 08:00-09:00 and 19:00-20:00, the two edges of the day -> accepted'

INSERT INTO space (location_id, name, space_type, capacity, credits_per_hour, price_per_hour, is_active) VALUES
  (1, 'Room Old', 'meeting_room', 6, 10, 900, false);
DO $$ BEGIN
  INSERT INTO booking (space_id, member_id, starts_at, ends_at)
    SELECT space_id, 1, '2026-12-17 10:00+07', '2026-12-17 11:00+07' FROM space WHERE name = 'Room Old';
  RAISE EXCEPTION 'FAIL 27: a booking on a retired space was accepted';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM NOT LIKE '%not active%' THEN RAISE; END IF;
  RAISE NOTICE 'PASS 27: a booking on Room Old (is_active = false) -> rejected';
END $$;

DO $$ BEGIN
  UPDATE location SET closes_at = '19:00' WHERE location_id = 1;
  RAISE EXCEPTION 'FAIL 28: new hours left booking 5 outside them';
EXCEPTION WHEN raise_exception THEN
  IF SQLERRM NOT LIKE '%would fall outside%' THEN RAISE; END IF;
  RAISE NOTICE 'PASS 28: closing Bangkok at 19:00 while booking 5 ends at 20:00 -> rejected';
END $$;

UPDATE space SET is_active = false WHERE space_id = 1;
UPDATE booking SET status = 'cancelled' WHERE booking_id = 5;
\echo 'PASS 29: Room A retired, then its booking 5 cancelled -> accepted (cancelling is never blocked)'

\echo '--- the amenity catalog'
INSERT INTO amenity (name) VALUES ('projector');
DO $$ BEGIN
  INSERT INTO amenity (name) VALUES ('Projector');
  RAISE EXCEPTION 'FAIL 30: a second spelling of projector was accepted';
EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'PASS 30: Projector after projector -> rejected (unique on lower(name))';
END $$;

\echo '--- cancelling gives the credits back'
UPDATE booking SET status = 'cancelled' WHERE booking_id = 2;   -- booking 2 was charged 10 (test 13)
DO $$ BEGIN
  IF (SELECT count(*) FROM credit_transaction WHERE booking_id = 2 AND kind = 'refund' AND delta = 10) <> 1
     OR (SELECT credit_balance FROM company WHERE company_id = 1) <> 15 THEN
    RAISE EXCEPTION 'FAIL 31: no refund, or the wrong one';
  END IF;
  RAISE NOTICE 'PASS 31: cancelling booking 2 wrote one refund of 10, balance 5 -> 15';
END $$;

UPDATE booking SET status = 'confirmed' WHERE booking_id = 2;   -- only the owner can do this
UPDATE booking SET status = 'cancelled' WHERE booking_id = 2;
DO $$ BEGIN
  IF (SELECT count(*) FROM credit_transaction WHERE booking_id = 2 AND kind = 'refund') <> 1
     OR (SELECT credit_balance FROM company WHERE company_id = 1) <> 15 THEN
    RAISE EXCEPTION 'FAIL 32: a booking was refunded twice';
  END IF;
  RAISE NOTICE 'PASS 32: re-confirmed and cancelled again -> still one refund, balance still 15';
END $$;

UPDATE booking SET status = 'cancelled' WHERE booking_id = 4;   -- never charged credits (paid by card)
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM credit_transaction WHERE booking_id = 4) THEN
    RAISE EXCEPTION 'FAIL 33: a refund for a booking that was never charged';
  END IF;
  RAISE NOTICE 'PASS 33: cancelling booking 4, which had no debit -> no ledger row';
END $$;

\echo '--- all tests ran'
