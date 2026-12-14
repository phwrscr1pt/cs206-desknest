-- DeskNest — does the D2 schema answer all 8 questions of D1?  (a schema check, NOT D3)
-- A small, deterministic dataset (3 locations, 2 weeks), then one sketch query per question.
-- D3 will replace the data with a generator of >= 1,000 bookings and check every result by a second query.
--   psql -v ON_ERROR_STOP=1 -f D2_schema/D2-schema.sql -f work/questions-check.sql

INSERT INTO currency VALUES ('THB', 'Thai baht'), ('SGD', 'Singapore dollar'), ('EUR', 'Euro'), ('USD', 'US dollar');
INSERT INTO location (name, city, country_code, currency_code, timezone, opens_at, closes_at) VALUES
  ('BKK Sukhumvit',    'Bangkok',   'TH', 'THB', 'Asia/Bangkok',   '08:00', '20:00'),
  ('SG Tanjong Pagar', 'Singapore', 'SG', 'SGD', 'Asia/Singapore', '08:00', '20:00'),
  ('BCN Poblenou',     'Barcelona', 'ES', 'EUR', 'Europe/Madrid',  '08:00', '20:00');

-- 4 meeting rooms (4, 6, 8, 12 people) and 6 desks per location; prices from THB by a fixed factor
INSERT INTO space (location_id, name, space_type, capacity, credits_per_hour, price_per_hour)
SELECT l.location_id, 'Room ' || c, 'meeting_room', c, 2 * c,
       round(150 * c * CASE l.currency_code WHEN 'THB' THEN 1 WHEN 'SGD' THEN 0.04 ELSE 0.026 END, 2)
FROM location l CROSS JOIN unnest(ARRAY[4, 6, 8, 12]) AS c;
INSERT INTO space (location_id, name, space_type, capacity, credits_per_hour, price_per_hour)
SELECT l.location_id, 'Desk ' || d, CASE WHEN d <= 4 THEN 'hot_desk' ELSE 'fixed_desk' END, 1, 2,
       round(120 * CASE l.currency_code WHEN 'THB' THEN 1 WHEN 'SGD' THEN 0.04 ELSE 0.026 END, 2)
FROM location l CROSS JOIN generate_series(1, 6) AS d;

-- the twist: each location offers different amenities, each room has different equipment
INSERT INTO amenity (name) VALUES ('shower'), ('lockers'), ('cafe'), ('phone booth'),
                                  ('whiteboard'), ('projector'), ('video kit'), ('standing desk');
INSERT INTO location_amenity
SELECT l.location_id, a.amenity_id FROM location l JOIN amenity a ON
  (l.city = 'Bangkok'   AND a.name IN ('shower', 'lockers', 'cafe')) OR
  (l.city = 'Singapore' AND a.name IN ('lockers', 'cafe', 'phone booth')) OR
  (l.city = 'Barcelona' AND a.name IN ('shower', 'cafe'));
INSERT INTO space_amenity (space_id, amenity_id)
SELECT s.space_id, a.amenity_id FROM space s JOIN location l USING (location_id) JOIN amenity a ON
  (s.space_type = 'meeting_room' AND a.name = 'whiteboard') OR
  (s.space_type = 'meeting_room' AND s.capacity >= 6 AND a.name = 'projector') OR
  (s.space_type = 'meeting_room' AND s.capacity = 12 AND a.name = 'video kit') OR
  (s.space_type = 'hot_desk' AND l.city = 'Singapore' AND a.name = 'standing desk');

-- 5 companies (4 members each) and 10 individual members
INSERT INTO company (name) VALUES ('Acme'), ('Borealis'), ('Cobalt'), ('Dune'), ('Ember');
INSERT INTO member (company_id, email, full_name, home_location_id)
SELECT CASE WHEN m <= 20 THEN (m - 1) / 4 + 1 END, 'm' || m || '@example.com', 'Member ' || m, (m % 3) + 1
FROM generate_series(1, 30) AS m;

-- bookings: 2 weeks (Mon 2026-11-30 .. Sun 12-13), four fixed slots a day per space so none overlap;
-- a slot is used or not by a fixed formula, so every run gives the same data
INSERT INTO booking (space_id, member_id, starts_at, ends_at, status)
SELECT s.space_id,
       ((s.space_id * 13 + d * 5 + h * 3) % 30) + 1,                 -- member: spread over all 30
       (day + make_time(h, 0, 0)) AT TIME ZONE l.timezone,
       (day + make_time(h + CASE WHEN (s.space_id + d) % 3 = 0 THEN 2 ELSE 1 END, 0, 0)) AT TIME ZONE l.timezone,
       CASE WHEN (s.space_id + d + h) % 10 = 0 THEN 'cancelled' ELSE 'confirmed' END
FROM space s JOIN location l USING (location_id)
CROSS JOIN generate_series(0, 13) AS d
CROSS JOIN LATERAL (SELECT date '2026-11-30' + d AS day) AS dd
CROSS JOIN unnest(ARRAY[9, 11, 14, 16]) AS h
WHERE (s.space_id * 7 + d * 3 + h) % 10 < 6;

-- doors: each confirmed booking gets a building-door event 5 minutes before it starts, except every 7th (a no-show)
INSERT INTO access_event (member_id, location_id, space_id, source, occurred_at)
SELECT b.member_id, s.location_id, NULL, 'door', b.starts_at - interval '5 minutes'
FROM booking b JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND b.booking_id % 7 <> 0;

-- credits: grants first (the trigger rejects a debit the balance cannot cover), then one debit per company
-- booking, and a refund for each cancelled one. Ember gets just enough to be "close to running out".
INSERT INTO credit_transaction (company_id, kind, delta)
SELECT m.company_id, 'plan_grant',
       sum(sp.credits_per_hour * extract(epoch FROM b.ends_at - b.starts_at) / 3600)::int
       + CASE m.company_id WHEN 5 THEN 20 ELSE 1500 END
FROM booking b JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NOT NULL
GROUP BY m.company_id;
INSERT INTO credit_transaction (company_id, booking_id, kind, delta)
SELECT m.company_id, b.booking_id, 'booking',
       -(sp.credits_per_hour * extract(epoch FROM b.ends_at - b.starts_at) / 3600)::int
FROM booking b JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NOT NULL;
INSERT INTO credit_transaction (company_id, booking_id, kind, delta)
SELECT company_id, booking_id, 'refund', -delta
FROM credit_transaction ct JOIN booking b USING (booking_id)
WHERE ct.kind = 'booking' AND b.status = 'cancelled';

-- money: individual members pay each confirmed booking by card; each company bought its plan at a location
INSERT INTO payment (kind, booking_id, amount_local, paid_at)
SELECT 'booking', b.booking_id, sp.price_per_hour * extract(epoch FROM b.ends_at - b.starts_at) / 3600, b.starts_at
FROM booking b JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NULL AND b.status = 'confirmed';
INSERT INTO payment (kind, company_id, location_id, amount_local, paid_at)
SELECT 'plan', c.company_id, (c.company_id % 3) + 1, 20000 * CASE (c.company_id % 3) + 1 WHEN 1 THEN 1 WHEN 2 THEN 0.04 ELSE 0.026 END,
       timestamptz '2026-11-30 09:00+07'
FROM company c;

-- exchange rates on weekdays only, so Q5 must take "the latest rate on or before the day"
INSERT INTO exchange_rate (currency_code, rate_date, usd_per_unit)
SELECT c, day::date, r
FROM (VALUES ('THB', 0.0286), ('SGD', 0.7400), ('EUR', 1.0800)) AS v (c, r)
CROSS JOIN generate_series(date '2026-11-27', date '2026-12-13', interval '1 day') AS day
WHERE extract(isodow FROM day) < 6;

\echo
\echo '=== rows'
SELECT (SELECT count(*) FROM booking) AS bookings, (SELECT count(*) FROM access_event) AS access_events,
       (SELECT count(*) FROM credit_transaction) AS credit_txs, (SELECT count(*) FROM payment) AS payments;

\echo '=== Q1  free meeting rooms in BKK Sukhumvit, Thu 2026-12-03 10:00-12:00 local'
SELECT s.name, s.capacity
FROM space s JOIN location l USING (location_id)
WHERE l.name = 'BKK Sukhumvit' AND s.space_type = 'meeting_room' AND s.is_active
  AND NOT EXISTS (
    SELECT 1 FROM booking b
    WHERE b.space_id = s.space_id AND b.status = 'confirmed'
      AND tstzrange(b.starts_at, b.ends_at, '[)')
       && tstzrange(timestamp '2026-12-03 10:00' AT TIME ZONE l.timezone,
                    timestamp '2026-12-03 12:00' AT TIME ZONE l.timezone, '[)'))
ORDER BY s.capacity;

\echo '=== Q2  credit balance per company (and the ledger sum beside it)'
SELECT c.name, c.credit_balance,
       (SELECT COALESCE(sum(delta), 0) FROM credit_transaction ct WHERE ct.company_id = c.company_id) AS ledger_sum
FROM company c ORDER BY c.company_id;

\echo '=== Q3  utilisation of each meeting room per week, Barcelona (booked hours / open hours)'
SELECT s.name,
       (date_trunc('week', b.starts_at AT TIME ZONE l.timezone))::date AS week_monday,
       round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1) AS booked_h,
       round(7 * extract(epoch FROM l.closes_at - l.opens_at) / 3600, 1) AS open_h,
       round(100 * sum(extract(epoch FROM b.ends_at - b.starts_at))
                 / (7 * extract(epoch FROM l.closes_at - l.opens_at)), 1) AS utilisation_pct
FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room' AND l.city = 'Barcelona'
GROUP BY s.name, s.capacity, week_monday, l.closes_at, l.opens_at
ORDER BY s.capacity, week_monday;

\echo '=== Q4  members who booked but never checked in (no door/Wi-Fi event 15 min before start .. end)'
SELECT m.full_name, count(*) AS bookings_without_checkin
FROM booking b JOIN member m USING (member_id) JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND b.ends_at < timestamptz '2026-12-14 00:00+07'
  AND NOT EXISTS (
    SELECT 1 FROM access_event a
    WHERE a.member_id = b.member_id AND a.location_id = s.location_id
      AND a.occurred_at >= b.starts_at - interval '15 minutes' AND a.occurred_at < b.ends_at)
GROUP BY m.member_id, m.full_name
ORDER BY bookings_without_checkin DESC, m.member_id
LIMIT 5;

\echo '=== Q5  revenue per location, local currency and USD (rate: latest on or before the local payment day)'
WITH p AS (
  SELECT pay.amount_local, pay.paid_at, COALESCE(pay.location_id, sp.location_id) AS location_id
  FROM payment pay
  LEFT JOIN booking b ON b.booking_id = pay.booking_id
  LEFT JOIN space sp ON sp.space_id = b.space_id
)
SELECT l.name, l.currency_code,
       sum(p.amount_local) AS revenue_local,
       round(sum(p.amount_local * r.usd_per_unit), 2) AS revenue_usd
FROM p JOIN location l USING (location_id)
CROSS JOIN LATERAL (
  SELECT x.usd_per_unit FROM exchange_rate x
  WHERE x.currency_code = l.currency_code AND x.rate_date <= (p.paid_at AT TIME ZONE l.timezone)::date
  ORDER BY x.rate_date DESC LIMIT 1) AS r
GROUP BY l.location_id, l.name, l.currency_code
ORDER BY l.location_id;

\echo '=== Q6  companies close to running out (fewer than 7 days of credits at the last 30 days net spend)'
WITH spend AS (
  SELECT company_id, -sum(delta) / 30.0 AS per_day
  FROM credit_transaction
  WHERE kind IN ('booking', 'refund') AND created_at >= now() - interval '30 days'
  GROUP BY company_id
)
SELECT c.name, c.credit_balance, round(s.per_day, 1) AS credits_per_day,
       round(c.credit_balance / s.per_day, 1) AS days_left
FROM company c JOIN spend s USING (company_id)
WHERE s.per_day > 0 AND c.credit_balance < 7 * s.per_day
ORDER BY days_left;

\echo '=== Q7  most used amenities (booked hours of spaces that have them)'
SELECT a.name, round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1) AS booked_hours,
       count(*) AS bookings
FROM amenity a JOIN space_amenity sa USING (amenity_id) JOIN booking b ON b.space_id = sa.space_id
WHERE b.status = 'confirmed'
GROUP BY a.name ORDER BY booked_hours DESC;

\echo '=== Q8  average booking length by room size (meeting rooms)'
SELECT s.capacity AS room_size, count(*) AS bookings,
       round(avg(extract(epoch FROM b.ends_at - b.starts_at)) / 60) AS avg_minutes
FROM booking b JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room'
GROUP BY s.capacity ORDER BY s.capacity;
