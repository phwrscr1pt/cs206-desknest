-- DeskNest — D3 seed.  Runs on a database that already has D2_schema/D2-schema.sql:
--   psql -v ON_ERROR_STOP=1 --single-transaction -f D2_schema/D2-schema.sql -f D3_data_queries/seed.sql
-- Plain SQL, no psql backslash commands, so it also runs pasted into DBeaver. The window is written
-- out as dates rather than parameters: one run, one window, nothing to pass in.
--
-- Five decisions this file makes, in one place, because everything else follows from them:
--  1. Window    Mon 2026-09-21 .. Sun 2026-12-20 = 91 days = 13 whole ISO weeks, so every week
--               Q3 reports (Mon-Sun, local time) is complete.
--  2. As-of     2026-12-15. queries.sql reads that date, never now(), so its recorded output is
--               the same next week. The window runs 5 days past it on purpose: Q1 is "free spaces
--               now", so there must be bookings in the future.
--  3. Scale     chosen by occupancy, not by a row count. D1 §5's 1,500 bookings/day is 1,200 desk
--               bookings over 450 desks = 2.67 per desk per day; at a realistic 3-hour desk stay
--               that is 93% of every desk's opening hours on a working day, and at 4 hours it is
--               124%, which cannot happen. So this file sets how full the spaces are and lets the
--               row count fall out. D3's write-up reports what came out and the gap to D1 §5.
--  4. Random    none. seed_u(key) is md5 of a key, so two runs produce identical data, and the
--               recorded query output can be compared byte for byte. No random(), no setseed.
--               Every index drawn from it uses floor(): in Postgres ::int ROUNDS, so (u*2)::int gives
--               0, 1 or 2, which silently skewed three of the draws in the first version of this file.
--               booking.created_at, credit_transaction.created_at and payment.paid_at all default
--               to now() in the schema, so every INSERT below sets them explicitly.
--  5. Zone     the date-to-timestamptz casts below ((date ...)::timestamptz, generate_series over
--               dates) read the session's time zone, so without the next line a server on UTC writes
--               different rows from a client in Bangkok (tested 2026-12-15: 174,902 access events
--               instead of 174,150). Pinned to the zone the recorded outputs were made in.
SET TimeZone = 'Asia/Bangkok';

CREATE FUNCTION seed_u(k text) RETURNS double precision
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
  SELECT (('x' || substr(md5(k), 1, 8))::bit(32)::bigint & 2147483647)::float8 / 2147483647.0
$$;

-- ===================================================================== reference data
INSERT INTO currency VALUES
  ('THB', 'Thai baht'), ('SGD', 'Singapore dollar'), ('EUR', 'Euro'), ('USD', 'US dollar');

INSERT INTO location (name, city, country_code, currency_code, timezone, opens_at, closes_at) VALUES
  ('BKK Sukhumvit',    'Bangkok',   'TH', 'THB', 'Asia/Bangkok',   '08:00', '20:00'),
  ('SG Tanjong Pagar', 'Singapore', 'SG', 'SGD', 'Asia/Singapore', '08:00', '20:00'),
  ('BCN Poblenou',     'Barcelona', 'ES', 'EUR', 'Europe/Madrid',  '08:00', '20:00');

-- Rates start 60 days before the window: a card payment is made when the booking is created, and a
-- booking can be created up to 45 days ahead, so paid_at reaches back before win_start. Q5 takes the
-- latest rate on or before the payment day, and weekends have none, so it must look backwards.
-- The rates drift, so Q5 cannot be right by accident with one fixed number per currency.
INSERT INTO exchange_rate (currency_code, rate_date, usd_per_unit)
SELECT v.c, d::date,
       round((v.base * (1 + 0.04 * sin(extract(epoch FROM d) / 86400.0 / 23.0)))::numeric, 8)
FROM (VALUES ('THB', 0.0286), ('SGD', 0.7400), ('EUR', 1.0800)) AS v (c, base)
CROSS JOIN generate_series(date '2026-09-21' - 60, date '2026-09-21' + 90, interval '1 day') AS d
WHERE extract(isodow FROM d) < 6;

INSERT INTO amenity (name) VALUES
  ('shower'), ('lockers'), ('cafe'), ('bike parking'), ('phone booth'),   -- building facilities
  ('whiteboard'), ('projector'), ('video kit'), ('conference phone');     -- room equipment

-- What each building offers: different per location, which is half of the twist.
INSERT INTO location_amenity (location_id, amenity_id)
SELECT l.location_id, a.amenity_id
FROM location l JOIN amenity a ON
     (l.city = 'Bangkok'   AND a.name IN ('shower', 'lockers', 'cafe'))
  OR (l.city = 'Singapore' AND a.name IN ('lockers', 'cafe', 'phone booth', 'bike parking'))
  OR (l.city = 'Barcelona' AND a.name IN ('shower', 'cafe', 'bike parking'));

-- 510 spaces = 3 x (20 meeting rooms + 100 hot desks + 50 fixed desks), the size in D1 §5.
-- 4 rooms at each of 5 capacities, so Q8 has five room sizes to average over.
INSERT INTO space (location_id, name, space_type, capacity, credits_per_hour, price_per_hour, is_active)
SELECT l.location_id,
       'Room ' || c.cap || upper(chr(64 + n)),
       'meeting_room', c.cap, 2 * c.cap,
       round((40 * c.cap * fx.f)::numeric, 2),
       seed_u('active:room:' || l.location_id || ':' || c.cap || ':' || n) > 0.02
FROM location l
CROSS JOIN unnest(ARRAY[4, 6, 8, 12, 20]) AS c(cap)
CROSS JOIN generate_series(1, 4) AS n
CROSS JOIN LATERAL (SELECT CASE l.currency_code WHEN 'THB' THEN 1.0 WHEN 'SGD' THEN 0.043 ELSE 0.030 END AS f) fx;

INSERT INTO space (location_id, name, space_type, capacity, credits_per_hour, price_per_hour, is_active)
SELECT l.location_id,
       CASE WHEN d <= 100 THEN 'Hot desk ' || d ELSE 'Fixed desk ' || (d - 100) END,
       CASE WHEN d <= 100 THEN 'hot_desk' ELSE 'fixed_desk' END,
       1,
       CASE WHEN d <= 100 THEN 2 ELSE 3 END,
       round(((CASE WHEN d <= 100 THEN 120 ELSE 150 END) * fx.f)::numeric, 2),
       seed_u('active:desk:' || l.location_id || ':' || d) > 0.02
FROM location l
CROSS JOIN generate_series(1, 150) AS d
CROSS JOIN LATERAL (SELECT CASE l.currency_code WHEN 'THB' THEN 1.0 WHEN 'SGD' THEN 0.043 ELSE 0.030 END AS f) fx;

-- Room equipment: the other half of the twist. This is deliberately independent of
-- location_amenity -- a projector in a room is not the building offering a projector --
-- and D3's write-up says so, because nothing in the schema ties the two together.
INSERT INTO space_amenity (space_id, amenity_id, quantity)
SELECT s.space_id, a.amenity_id,
       CASE WHEN a.name = 'whiteboard' AND s.capacity >= 12 THEN 2 ELSE 1 END
FROM space s JOIN amenity a ON
     (s.space_type = 'meeting_room' AND a.name = 'whiteboard')
  OR (s.space_type = 'meeting_room' AND s.capacity >= 6  AND a.name = 'projector')
  OR (s.space_type = 'meeting_room' AND s.capacity >= 12 AND a.name = 'video kit')
  OR (s.space_type = 'meeting_room' AND s.capacity >= 8  AND a.name = 'conference phone');

-- 300 companies, 1,000 individual members, 3,000 company members (10 each): D1 §5.
INSERT INTO company (name, created_at)
SELECT 'Company ' || lpad(c::text, 3, '0'),
       (date '2026-09-21' - 400 + floor(seed_u('cstart:' || c) * 380)::int)::timestamptz
FROM generate_series(1, 300) AS c;

INSERT INTO member (company_id, email, full_name, home_location_id, joined_at)
SELECT CASE WHEN m <= 3000 THEN (m - 1) / 10 + 1 END,
       'member' || m || '@example.com',
       'Member ' || m,
       1 + floor(seed_u('home:' || m) * 3)::int % 3,
       (date '2026-09-21' - 365 + floor(seed_u('joined:' || m) * 330)::int)::timestamptz
FROM generate_series(1, 4000) AS m;

-- One running plan per company, sized from headcount. Q2 reads the ledger, not this table, but the
-- plan is what the company bought and D1 §3 says we store it.
INSERT INTO team_plan (company_id, monthly_credits, starts_on, ends_on)
SELECT c.company_id,
       greatest(100, round(10 * (60 + seed_u('plan:' || c.company_id) * 60))::int),
       (date '2026-09-21' - 300 + floor(seed_u('planstart:' || c.company_id) * 250)::int)::date,
       CASE WHEN seed_u('planend:' || c.company_id) < 0.1
            THEN (date '2026-09-21' + 121)::date END
FROM company c;

-- what went in:
SELECT (SELECT count(*) FROM location) AS locations, (SELECT count(*) FROM space) AS spaces,
       (SELECT count(*) FROM space WHERE NOT is_active) AS inactive_spaces,
       (SELECT count(*) FROM member) AS members, (SELECT count(*) FROM company) AS companies,
       (SELECT count(*) FROM exchange_rate) AS rates;

-- ===================================================================== bookings
-- Non-overlap is structural, not lucky: for each space and local day one tiling of the opening hours
-- is chosen, every tile is a candidate booking, and tiles never overlap by construction. So every one
-- of the inserts below passes booking_no_overlap on its first probe and the seed never retries.
-- How full the place is comes from the keep probability, not from the tiling: day of week, hour of
-- day and how desirable that particular space is.
CREATE TEMP TABLE tiling (space_type text, variant int, pattern int[]);
INSERT INTO tiling VALUES
  ('meeting_room', 0, '{1,1,1,1,1,1,1,1,1,1,1,1}'), ('meeting_room', 1, '{1,1,2,1,1,1,2,1,2}'),
  ('meeting_room', 2, '{2,1,1,2,1,1,2,2}'),          ('meeting_room', 3, '{2,2,2,2,2,2}'),
  ('meeting_room', 4, '{3,2,1,2,1,3}'),              ('meeting_room', 5, '{1,3,2,3,2,1}'),
  ('hot_desk', 0, '{3,3,3,3}'), ('hot_desk', 1, '{4,4,4}'), ('hot_desk', 2, '{8,4}'),
  ('hot_desk', 3, '{2,4,6}'),   ('hot_desk', 4, '{12}'),    ('hot_desk', 5, '{4,8}'),
  ('fixed_desk', 0, '{12}'), ('fixed_desk', 1, '{8,4}'), ('fixed_desk', 2, '{9,3}'),
  ('fixed_desk', 3, '{4,4,4}'), ('fixed_desk', 4, '{6,6}'), ('fixed_desk', 5, '{3,9}');

-- Who books: a weighted pool, so a few members book many times and most book a few.
CREATE TEMP TABLE mpool AS
SELECT m.home_location_id, m.member_id,
       (row_number() OVER (PARTITION BY m.home_location_id ORDER BY m.member_id, g) - 1)::int AS i
FROM member m
CROSS JOIN LATERAL generate_series(1, 1 + floor(seed_u('w:' || m.member_id) * 6)::int) AS g;
CREATE INDEX ON mpool (home_location_id, i);
CREATE TEMP TABLE mpool_n AS SELECT home_location_id, count(*)::int AS n FROM mpool GROUP BY 1;

INSERT INTO booking (space_id, member_id, starts_at, ends_at, status, created_at)
WITH sd AS (
  SELECT s.space_id, s.space_type, s.capacity, s.location_id, l.timezone, l.opens_at,
         (date '2026-09-21' + g)::date AS lday,
         seed_u('desir:' || s.space_id) AS desir
  FROM space s JOIN location l USING (location_id)
  CROSS JOIN generate_series(0, 90) AS g
  WHERE s.is_active
), blocks AS (
  SELECT sd.*, b.len, b.ord,
         (sum(b.len) OVER (PARTITION BY sd.space_id, sd.lday ORDER BY b.ord) - b.len)::int AS off_h
  FROM sd
  JOIN tiling t ON t.space_type = sd.space_type
   AND t.variant = least(5, floor(seed_u('tile:' || sd.space_id || ':' || sd.lday) * 6
        + CASE WHEN sd.space_type = 'meeting_room' THEN (sd.capacity - 4) / 8.0 ELSE 0 END)::int)
  CROSS JOIN LATERAL unnest(t.pattern) WITH ORDINALITY AS b(len, ord)
), weighted AS (
  -- How busy the hours a block covers are, averaged over the whole block, not taken from its first
  -- hour: a desk booked 08:00-20:00 covers the busy middle of the day, and judging it by 08:00 alone
  -- held desk occupancy about 10 points below rooms for no reason in the business.
  SELECT bl.*, hw.hour_w
  FROM blocks bl
  CROSS JOIN LATERAL (
    SELECT avg(w)::float8 AS hour_w
    FROM unnest((ARRAY[0.55,1.25,1.30,1.20,0.80,1.15,1.25,1.15,0.95,0.70,0.45,0.30])
                [bl.off_h + 1 : bl.off_h + bl.len]) AS w
  ) hw
), kept AS (
  SELECT bl.*,
         ((bl.lday + bl.opens_at) +  bl.off_h            * interval '1 hour') AT TIME ZONE bl.timezone AS starts_at,
         ((bl.lday + bl.opens_at) + (bl.off_h + bl.len)  * interval '1 hour') AT TIME ZONE bl.timezone AS ends_at
  FROM weighted bl
  WHERE seed_u('keep:' || bl.space_id || ':' || bl.lday || ':' || bl.ord) <
        least(0.95,
              (CASE bl.space_type WHEN 'meeting_room' THEN 0.56 WHEN 'hot_desk' THEN 0.46 ELSE 0.50 END)
            * (CASE extract(isodow FROM bl.lday) WHEN 6 THEN 0.30 WHEN 7 THEN 0.15 ELSE 1.00 END)
            * bl.hour_w
            * (0.65 + 0.70 * bl.desir))
), lead AS (
  SELECT k.*,
         CASE WHEN lu < 0.55 THEN 0
              WHEN lu < 0.80 THEN 2  + floor(seed_u('ld2:' || k.space_id || ':' || k.starts_at) * 6)::int
              WHEN lu < 0.95 THEN 8  + floor(seed_u('ld3:' || k.space_id || ':' || k.starts_at) * 13)::int
              ELSE               21  + floor(seed_u('ld4:' || k.space_id || ':' || k.starts_at) * 25)::int
         END AS lead_days
  FROM kept k, LATERAL (SELECT seed_u('ld:' || k.space_id || ':' || k.starts_at) AS lu) l
)
SELECT ld.space_id, mp.member_id, ld.starts_at, ld.ends_at,
       CASE WHEN seed_u('cxl:' || ld.space_id || ':' || ld.starts_at)
                 < least(0.35, 0.07 + 0.006 * ld.lead_days) THEN 'cancelled' ELSE 'confirmed' END,
       ld.starts_at - ld.lead_days * interval '1 day'
                    - seed_u('crh:' || ld.space_id || ':' || ld.starts_at) * interval '12 hours'
FROM lead ld
-- 10% of bookings are made by a member whose home is another location, so Q4's join on the booked
-- space's location is doing real work: joining on member.home_location_id instead would be wrong.
CROSS JOIN LATERAL (SELECT CASE WHEN seed_u('trav:' || ld.space_id || ':' || ld.starts_at) < 0.10
       THEN 1 + ((ld.location_id - 1 + 1 + floor(seed_u('tl:' || ld.space_id || ':' || ld.starts_at) * 2)::int) % 3)
       ELSE ld.location_id END AS pick_loc) pl
JOIN mpool_n mn ON mn.home_location_id = pl.pick_loc
JOIN mpool    mp ON mp.home_location_id = pl.pick_loc
                AND mp.i = floor(seed_u('mem:' || ld.space_id || ':' || ld.starts_at) * mn.n)::int;

-- what went in:
SELECT count(*) AS bookings,
       count(*) FILTER (WHERE status = 'cancelled') AS cancelled,
       round(100.0 * count(*) FILTER (WHERE status = 'cancelled') / count(*), 1) AS cancelled_pct,
       round(avg(extract(epoch FROM ends_at - starts_at) / 3600), 2) AS avg_hours
FROM booking;

-- ===================================================================== credits
-- Order matters, not dates: credit_tx_apply fires per row and company's CHECK (credit_balance >= 0)
-- is re-checked each time, so every grant goes in before any debit. A company buys roughly what it
-- will spend, times a factor between 1.0 and 1.6 -- some buy tight, some buy generously. Nothing is
-- planted to make Q6 return a particular company: the tight buyers are the ones that run low.
CREATE TEMP TABLE cspend AS
SELECT m.company_id,
       sum((sp.credits_per_hour * extract(epoch FROM b.ends_at - b.starts_at) / 3600)::int)::int AS debit_total
FROM booking b JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NOT NULL
GROUP BY m.company_id;

INSERT INTO credit_transaction (company_id, kind, delta, created_at)
SELECT cs.company_id, 'plan_grant',
       ceil(cs.debit_total * (1.00 + seed_u('fund:' || cs.company_id) * 0.60) / gm.n)::int,
       (date '2026-09-21' - 1 + (k - 1) * 30)::timestamptz + interval '9 hours'
FROM cspend cs
CROSS JOIN LATERAL (SELECT 3 AS n) gm                      -- three monthly grants over the 91 days
CROSS JOIN generate_series(1, gm.n) AS k
WHERE cs.debit_total > 0;

INSERT INTO credit_transaction (company_id, booking_id, kind, delta, created_at)
SELECT m.company_id, b.booking_id, 'booking',
       -(sp.credits_per_hour * extract(epoch FROM b.ends_at - b.starts_at) / 3600)::int,
       b.created_at
FROM booking b JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NOT NULL;

INSERT INTO credit_transaction (company_id, booking_id, kind, delta, created_at)
SELECT ct.company_id, ct.booking_id, 'refund', -ct.delta,
       greatest(b.created_at + interval '1 hour', b.starts_at - interval '2 hours')
FROM credit_transaction ct JOIN booking b USING (booking_id)
WHERE ct.kind = 'booking' AND b.status = 'cancelled';

-- a fifth of companies top up mid-window, and a few rows are corrected the only way the ledger allows
INSERT INTO credit_transaction (company_id, kind, delta, created_at)
SELECT c.company_id, 'top_up', 100 * (1 + floor(seed_u('tuamt:' || c.company_id) * 8)::int),
       (date '2026-09-21' + 45)::timestamptz + interval '11 hours'
FROM company c WHERE seed_u('tu:' || c.company_id) < 0.20;

INSERT INTO credit_transaction (company_id, kind, delta, created_at)
SELECT c.company_id, 'adjustment',
       CASE WHEN c.credit_balance > 500 AND seed_u('adjs:' || c.company_id) < 0.5
            THEN -(50 + floor(seed_u('adja:' || c.company_id) * 100)::int)
            ELSE   50 + floor(seed_u('adja:' || c.company_id) * 150)::int END,
       (date '2026-09-21' + 90)::timestamptz + interval '15 hours'
FROM company c WHERE seed_u('adj:' || c.company_id) < 0.05;

-- ===================================================================== money
-- Individual members (company_id IS NULL) pay each confirmed booking by card, when they book it.
INSERT INTO payment (kind, booking_id, amount_local, paid_at)
SELECT 'booking', b.booking_id,
       round((sp.price_per_hour * extract(epoch FROM b.ends_at - b.starts_at) / 3600)::numeric, 2),
       b.created_at
FROM booking b JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NULL AND b.status = 'confirmed';

-- A company pays for its plan and its top-ups at a location's desk, which is where D1 §7.3 counts
-- that revenue. The amount is the credits bought at the location's price for one credit.
INSERT INTO payment (kind, company_id, location_id, amount_local, paid_at)
SELECT CASE ct.kind WHEN 'plan_grant' THEN 'plan' ELSE 'top_up' END, ct.company_id, 1 + (ct.company_id % 3),
       round((ct.delta * 12 * CASE 1 + (ct.company_id % 3)
                                WHEN 1 THEN 1.0 WHEN 2 THEN 0.043 ELSE 0.030 END)::numeric, 2),
       ct.created_at
FROM credit_transaction ct
WHERE ct.kind IN ('plan_grant', 'top_up')
  AND ct.delta * 12 * CASE 1 + (ct.company_id % 3) WHEN 1 THEN 1.0 WHEN 2 THEN 0.043 ELSE 0.030 END >= 0.01;

-- ===================================================================== doors and Wi-Fi
-- One building-door event on arrival, a room door for half the meeting-room bookings, and a Wi-Fi
-- event at the start and roughly every 90 minutes after it. About 8% of confirmed bookings produce
-- nothing at all: those are the no-shows Q4 looks for. The location on every event is the location
-- of the space that was booked, never the member's home location, which is what makes Q4's join real.
INSERT INTO access_event (member_id, location_id, space_id, source, occurred_at)
SELECT b.member_id, sp.location_id, NULL, 'door',
       b.starts_at - seed_u('arr:' || b.space_id || ':' || b.starts_at) * interval '12 minutes'
FROM booking b JOIN space sp USING (space_id)
WHERE b.status = 'confirmed' AND seed_u('show:' || b.space_id || ':' || b.starts_at) > 0.08
UNION ALL
SELECT b.member_id, sp.location_id, sp.space_id, 'door', b.starts_at + interval '1 minute'
FROM booking b JOIN space sp USING (space_id)
WHERE b.status = 'confirmed' AND seed_u('show:' || b.space_id || ':' || b.starts_at) > 0.08
  AND sp.space_type = 'meeting_room'
  AND seed_u('rd:' || b.space_id || ':' || b.starts_at) < 0.50
UNION ALL
SELECT b.member_id, sp.location_id, NULL, 'wifi',
       b.starts_at + k * interval '90 minutes'
                   + seed_u('wf:' || b.space_id || ':' || b.starts_at || ':' || k) * interval '15 minutes'
FROM booking b JOIN space sp USING (space_id)
CROSS JOIN generate_series(0, floor(extract(epoch FROM b.ends_at - b.starts_at) / 5400)::int) AS k
WHERE b.status = 'confirmed' AND seed_u('show:' || b.space_id || ':' || b.starts_at) > 0.08;

DROP FUNCTION seed_u(text);

-- what went in:
SELECT (SELECT count(*) FROM booking) AS bookings, (SELECT count(*) FROM access_event) AS access_events,
       (SELECT count(*) FROM credit_transaction) AS credit_txs, (SELECT count(*) FROM payment) AS payments,
       (SELECT count(*) FROM team_plan) AS team_plans;
