-- A small, fixed fixture so the two-session test is readable and anyone can re-run it.
-- D3's seed is 46,553 bookings; here we want 2 rooms and one company whose balance is exactly
-- the number the test is about.
SET TimeZone = 'UTC';

INSERT INTO currency (currency_code, name) VALUES ('THB', 'Thai baht');

INSERT INTO location (location_id, name, city, country_code, currency_code, timezone, opens_at, closes_at)
VALUES (1, 'BKK Sukhumvit', 'Bangkok', 'TH', 'THB', 'Asia/Bangkok', '08:00', '20:00');

-- Two meeting rooms, 10 credits an hour. A 2-hour booking therefore costs 20 credits.
INSERT INTO space (space_id, location_id, name, space_type, capacity, credits_per_hour, price_per_hour)
VALUES (1, 1, 'Room 8A', 'meeting_room', 8, 10, 500.00),
       (2, 1, 'Room 8B', 'meeting_room', 8, 10, 500.00);

INSERT INTO company (company_id, name) VALUES (1, 'Acme Co');

INSERT INTO member (member_id, company_id, email, full_name, home_location_id)
VALUES (1, 1,    'ann@acme.example',  'Ann',  1),
       (2, 1,    'ben@acme.example',  'Ben',  1),
       (3, NULL, 'cara@example.com',  'Cara', 1);   -- individual, pays by card

-- Acme buys exactly 20 credits: enough for ONE 2-hour meeting room booking, not two.
INSERT INTO credit_transaction (company_id, kind, delta) VALUES (1, 'plan_grant', 20);

SELECT 'fixture' AS fixture, (SELECT count(*) FROM space) AS spaces,
       (SELECT count(*) FROM member) AS members,
       (SELECT credit_balance FROM company WHERE company_id = 1) AS acme_credits;
