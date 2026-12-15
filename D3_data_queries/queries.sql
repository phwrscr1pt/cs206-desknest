-- DeskNest D3 queries.  The eight questions of D1 §4, each answered and then checked.
--   psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/queries.sql
-- Runs on the database D2_schema/D2-schema.sql and D3_data_queries/seed.sql built.
-- Plain SQL, no psql backslash commands, so it also runs pasted into DBeaver.
-- Recorded output: D3_data_queries/queries.out.txt
--
-- Two decisions that apply to every query below:
--   As-of date  2026-12-15. No query reads now(), so the recorded output stays the same next week.
--               The seed's window runs to 2026-12-20, five days past it, so Q1 has future bookings
--               to work against.
--   Period      2026-09-21 00:00+07 .. 2026-12-15 00:00+07 for the five questions that take one.
--               These are absolute instants, not each location's local midnight. The cities are six
--               and seven hours apart (Bangkok +7, Singapore +8, Madrid +1 or +2), so the window is
--               local midnight in Bangkok only: in Barcelona it runs 2026-09-20 19:00 to
--               2026-12-14 18:00 local. One pair of bounds a reader can check was worth that to us,
--               and Q4's comment counts the bookings its end clips.
--               Q5 still converts at the LOCAL payment date, which is what D1 §4 asks for.
--
-- Every question is followed by a check: a second query that recomputes the answer another way, or
-- proves the parts add up to a total taken straight from the tables. Where a result is cut to its
-- first rows, the cut is in the query and the full row count is in the check beside it.

SET TimeZone = 'UTC';

-- =====================================================================================  Q1
-- Free meeting rooms in a location for a time range  (location, start, end -> room, capacity)
-- Free = no confirmed booking overlaps the range. Cancelled bookings do not hold a room, and an
-- inactive room cannot be booked at all, so both are out.
-- Input: BKK Sukhumvit, Thu 2026-12-17 10:00-12:00 Bangkok time.
SELECT 'Q1  free meeting rooms, BKK Sukhumvit, 2026-12-17 10:00-12:00 local' AS question;

SELECT s.name AS room, s.capacity
FROM space s
JOIN location l USING (location_id)
WHERE l.name = 'BKK Sukhumvit'
  AND s.space_type = 'meeting_room'
  AND s.is_active
  AND NOT EXISTS (
        SELECT 1 FROM booking b
        WHERE b.space_id = s.space_id
          AND b.status = 'confirmed'
          AND tstzrange(b.starts_at, b.ends_at, '[)') && tstzrange(
                timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone,
                timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone, '[)'))
ORDER BY s.capacity, s.name;

-- Check: the rooms of that location split into exactly three groups and the groups add up to 20.
SELECT 'Q1 check  every meeting room of the location, by why it is or is not offered' AS check;

SELECT CASE
         WHEN NOT s.is_active THEN 'inactive, never offered'
         WHEN EXISTS (SELECT 1 FROM booking b
                      WHERE b.space_id = s.space_id AND b.status = 'confirmed'
                        AND tstzrange(b.starts_at, b.ends_at, '[)') && tstzrange(
                              timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone,
                              timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone, '[)'))
              THEN 'busy, a confirmed booking overlaps'
         ELSE 'free, returned by Q1'
       END AS group_, count(*) AS rooms
FROM space s JOIN location l USING (location_id)
WHERE l.name = 'BKK Sukhumvit' AND s.space_type = 'meeting_room'
GROUP BY 1 ORDER BY 1;

-- Check: a cancelled booking must not hold a room. These rooms overlap the range with a cancelled
-- booking and no confirmed one, so Q1 must have returned every one of them.
SELECT 'Q1 check  rooms free only because the overlapping booking was cancelled' AS check;

SELECT s.name AS room, count(*) AS overlapping_cancelled_bookings
FROM space s JOIN location l USING (location_id)
JOIN booking b ON b.space_id = s.space_id AND b.status = 'cancelled'
 AND tstzrange(b.starts_at, b.ends_at, '[)') && tstzrange(
       timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone,
       timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone, '[)')
WHERE l.name = 'BKK Sukhumvit' AND s.space_type = 'meeting_room' AND s.is_active
  AND NOT EXISTS (SELECT 1 FROM booking c
                  WHERE c.space_id = s.space_id AND c.status = 'confirmed'
                    AND tstzrange(c.starts_at, c.ends_at, '[)') && tstzrange(
                          timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone,
                          timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone, '[)'))
GROUP BY s.name ORDER BY s.name;

-- Check: the half-open '[)' boundary, tested without using a range type at all. Two periods overlap
-- when one starts before the other ends and ends after the other starts, so the NOT EXISTS below says
-- "free" in plain comparisons, by a route that shares no code with the answer query. The seed tiles
-- each room's opening day end to end, so some of these rooms have a booking finishing exactly at 10:00
-- or starting exactly at 12:00. Touching at an endpoint is not overlapping, so every room listed here
-- must also be in Q1's eight. Written '[]' instead, Q1 would drop them and this list would not.
SELECT 'Q1 check  free rooms whose booking touches the range at an endpoint' AS check;

SELECT s.name AS room,
       count(*) FILTER (WHERE b.ends_at   = timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone) AS ends_exactly_at_10,
       count(*) FILTER (WHERE b.starts_at = timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone) AS starts_exactly_at_12
FROM space s JOIN location l USING (location_id)
JOIN booking b ON b.space_id = s.space_id AND b.status = 'confirmed'
 AND (b.ends_at   = timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone
   OR b.starts_at = timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone)
WHERE l.name = 'BKK Sukhumvit' AND s.space_type = 'meeting_room' AND s.is_active
  AND NOT EXISTS (
        SELECT 1 FROM booking c
        WHERE c.space_id = s.space_id AND c.status = 'confirmed'
          AND c.starts_at < timestamp '2026-12-17 12:00' AT TIME ZONE l.timezone
          AND c.ends_at   > timestamp '2026-12-17 10:00' AT TIME ZONE l.timezone)
GROUP BY s.name ORDER BY s.name;

-- =====================================================================================  Q2
-- Credit balance per company  (-> company, balance)
-- The balance is the sum of the company's credit movements, which is what D1 §4 defines it as.
-- company.credit_balance is a running total the trigger keeps; this query does not read it, so the
-- check below can compare the two and catch a balance that has drifted from its ledger.
-- 300 companies: the ten lowest are shown, the check counts all of them.
SELECT 'Q2  credit balance per company, the ten lowest (300 companies in all)' AS question;

SELECT c.name AS company, COALESCE(sum(ct.delta), 0) AS balance
FROM company c
LEFT JOIN credit_transaction ct USING (company_id)
GROUP BY c.company_id, c.name
ORDER BY balance, c.company_id
LIMIT 10;

-- Check: the ledger sum and the running total must agree for all 300 companies. Two independent paths
-- to one number, so this fails if the trigger ever drifts from the ledger it is meant to follow.
-- A "ledger sum below zero" column would belong here, but it could never be anything but 0: the CHECK
-- on company rejects the insert that would create it, so it would report success in every database.
SELECT 'Q2 check  ledger sum against company.credit_balance, all companies' AS check;

SELECT count(*) AS companies,
       count(*) FILTER (WHERE c.credit_balance <> (SELECT COALESCE(sum(delta), 0)
                                                   FROM credit_transaction ct
                                                   WHERE ct.company_id = c.company_id)) AS balance_differs_from_ledger
FROM company c;

-- Check: D1 §6 says the balance must never go negative, and that is about the balance over TIME, not
-- only where it ends up. A company could finish the window at 400 and still have dipped below zero in
-- October, and nothing in the final state would say so. This replays each ledger in created_at order
-- and takes the lowest point it reached. The first number must be 0 and the last must not be negative.
SELECT 'Q2 check  did any balance dip below zero at any point in the window' AS check;

SELECT count(*) FILTER (WHERE low < 0) AS companies_that_went_negative,
       count(*)                        AS companies_replayed,
       min(low)                        AS lowest_balance_anyone_reached
FROM (
  SELECT company_id, min(running) AS low
  FROM (
    SELECT company_id,
           sum(delta) OVER (PARTITION BY company_id ORDER BY created_at, credit_tx_id) AS running
    FROM credit_transaction
  ) r
  GROUP BY company_id
) t;

-- Check: what the movements are made of. Adding the per-kind sums back up is an identity of GROUP BY
-- and proves nothing by itself, so the TOTAL row takes its number from the OTHER table,
-- company.credit_balance, and its count is how many of the five kinds the schema allows actually occur.
SELECT 'Q2 check  the ledger by kind, against the balances held in company' AS check;

SELECT kind, movements, credits FROM (
  SELECT kind, count(*) AS movements, sum(delta) AS credits, 1 AS ord
  FROM credit_transaction GROUP BY kind
  UNION ALL  -- the total is not a rollup of the rows above: it comes from the other table
  SELECT 'TOTAL, from company.credit_balance (count = kinds of 5)',
         (SELECT count(DISTINCT kind) FROM credit_transaction),
         (SELECT sum(credit_balance) FROM company), 2
) t
ORDER BY ord, credits DESC;

-- =====================================================================================  Q3
-- Utilisation of each room per week  (location, week -> room, booked h, open h, %)
-- Booked hours are confirmed bookings only, counted in the week their local start date falls in
-- (Mon-Sun, the location's own time). Open hours are the location's opening hours times seven,
-- which is 12 h x 7 = 84 h for all three locations.
-- D1 says EACH room, so the query starts from space and LEFT JOINs the bookings. Starting from booking
-- would drop a room that was empty all week, and an empty room is the one a location manager most wants
-- named. Inactive rooms are listed too, with the flag, because their 0% is a different fact from an
-- active room's 0%.
-- Input: BCN Poblenou, the week of Mon 2026-11-30.
SELECT 'Q3  utilisation per meeting room, BCN Poblenou, week of 2026-11-30' AS question;

SELECT s.name AS room, s.capacity, s.is_active,
       round(COALESCE(sum(extract(epoch FROM b.ends_at - b.starts_at)), 0) / 3600, 1) AS booked_h,
       round(7 * extract(epoch FROM l.closes_at - l.opens_at) / 3600, 1) AS open_h,
       round(100 * COALESCE(sum(extract(epoch FROM b.ends_at - b.starts_at)), 0)
                 / (7 * extract(epoch FROM l.closes_at - l.opens_at)), 1) AS utilisation_pct
FROM space s
JOIN location l USING (location_id)
LEFT JOIN booking b ON b.space_id = s.space_id
                   AND b.status = 'confirmed'
                   AND date_trunc('week', b.starts_at AT TIME ZONE l.timezone) = timestamp '2026-11-30 00:00'
WHERE l.name = 'BCN Poblenou'
  AND s.space_type = 'meeting_room'
GROUP BY s.space_id, s.name, s.capacity, s.is_active, l.opens_at, l.closes_at
ORDER BY utilisation_pct DESC, s.name;

-- Check: every room-week that exists, not only the ones with a booking. 60 meeting rooms x 13 weeks is
-- 780, and the denominator below has to read 780: an earlier version of this check counted from booking
-- and measured 754, which is the same mistake the answer query made. No room-week may exceed 100%,
-- which is what booking_no_overlap and the opening-hours seed together should guarantee.
SELECT 'Q3 check  all 780 room-weeks, including the empty ones' AS check;

SELECT count(*) FILTER (WHERE pct > 100) AS room_weeks_over_100_pct,
       count(*)                          AS room_weeks_measured,
       count(*) FILTER (WHERE pct = 0)   AS room_weeks_with_no_booking,
       max(pct)                          AS highest_utilisation_pct
FROM (
  SELECT round(100 * COALESCE(sum(extract(epoch FROM b.ends_at - b.starts_at)), 0)
                   / (7 * extract(epoch FROM l.closes_at - l.opens_at)), 1) AS pct
  FROM space s
  JOIN location l USING (location_id)
  CROSS JOIN generate_series(timestamp '2026-09-21 00:00', timestamp '2026-12-14 00:00', interval '1 week') AS wk
  LEFT JOIN booking b ON b.space_id = s.space_id AND b.status = 'confirmed'
                     AND date_trunc('week', b.starts_at AT TIME ZONE l.timezone) = wk
  WHERE s.space_type = 'meeting_room'
  GROUP BY s.space_id, wk, l.opens_at, l.closes_at
) w;

-- Check: open_h is 84 because a week is seven whole days. That is only true if every week in the
-- window is complete, so this counts the local days the seed actually filled in each one. Every row
-- must read 7, and there must be 13 rows, which is the 91 days the seed covers.
-- A partial week would make utilisation look lower than it is, and nothing else in the file would say so.
SELECT 'Q3 check  are all the weeks in the window whole weeks' AS check;

SELECT days_in_the_week, count(*) AS weeks
FROM (
  SELECT date_trunc('week', b.starts_at AT TIME ZONE l.timezone) AS wk,
         count(DISTINCT (b.starts_at AT TIME ZONE l.timezone)::date) AS days_in_the_week
  FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
  WHERE l.name = 'BCN Poblenou' AND b.status = 'confirmed'
  GROUP BY 1
) w
GROUP BY days_in_the_week ORDER BY days_in_the_week;

-- =====================================================================================  Q4
-- Members who booked but never checked in  (period -> member, number of such bookings)
-- A no-show is a confirmed booking that has already finished and has no door or Wi-Fi event by that
-- member, AT THE LOCATION OF THE BOOKED SPACE, from 15 minutes before the start to the end.
-- The location comes from the space, not from member.home_location_id: a tenth of the bookings in
-- this data are made away from home, so the two are not the same join.
-- The period end is an absolute instant, which in Barcelona is 2026-12-14 18:00 local, so it leaves out
-- 48 Barcelona bookings that ran into that last evening. They are confirmed and finished, and a reader
-- going by local dates would expect them. Bounding on (ends_at AT TIME ZONE l.timezone) would include
-- them; we kept one pair of bounds for the whole file and are saying what it costs instead of hiding it.
-- Ten worst shown; the check counts every member and every booking.
SELECT 'Q4  members who booked but never checked in, 2026-09-21..2026-12-15, worst ten' AS question;

SELECT m.full_name AS member, m.email, count(*) AS bookings_without_checkin
FROM booking b
JOIN member m USING (member_id)
JOIN space s USING (space_id)
WHERE b.status = 'confirmed'
  AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
  AND b.ends_at   <  timestamptz '2026-12-15 00:00+07'
  AND NOT EXISTS (
        SELECT 1 FROM access_event a
        WHERE a.member_id   = b.member_id
          AND a.location_id = s.location_id
          AND a.occurred_at >= b.starts_at - interval '15 minutes'
          AND a.occurred_at <  b.ends_at)
GROUP BY m.member_id, m.full_name, m.email
ORDER BY bookings_without_checkin DESC, m.member_id
LIMIT 10;

-- Check: the two halves are counted separately, the no-shows with NOT EXISTS and the checked-in ones
-- with EXISTS, and only then added up against the total taken straight from booking. Deriving one half
-- by subtracting the other would make the sum true whatever the no-show count was.
-- Each half is a WHERE-clause predicate, which Postgres plans as one hash anti-join or semi-join over
-- access_event. Written instead as EXISTS inside the SELECT list it loops over access_event once per
-- booking, and this check took over two minutes; as written it takes well under a second. That is the
-- same lesson as D3's indexes, in a query with no index involved.
SELECT 'Q4 check  checked in + not checked in = all finished confirmed bookings' AS check;

SELECT t.finished_confirmed_bookings,
       y.checked_in,
       n.no_show,
       y.checked_in + n.no_show AS the_two_halves_added_up,
       round(100.0 * n.no_show / t.finished_confirmed_bookings, 1) AS no_show_pct,
       n.members_with_a_no_show
FROM (
  SELECT count(*) AS finished_confirmed_bookings
  FROM booking b
  WHERE b.status = 'confirmed'
    AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
    AND b.ends_at   <  timestamptz '2026-12-15 00:00+07'
) t
CROSS JOIN (
  SELECT count(*) AS no_show, count(DISTINCT b.member_id) AS members_with_a_no_show
  FROM booking b JOIN space s USING (space_id)
  WHERE b.status = 'confirmed'
    AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
    AND b.ends_at   <  timestamptz '2026-12-15 00:00+07'
    AND NOT EXISTS (
          SELECT 1 FROM access_event a
          WHERE a.member_id   = b.member_id
            AND a.location_id = s.location_id
            AND a.occurred_at >= b.starts_at - interval '15 minutes'
            AND a.occurred_at <  b.ends_at)
) n
CROSS JOIN (
  SELECT count(*) AS checked_in
  FROM booking b JOIN space s USING (space_id)
  WHERE b.status = 'confirmed'
    AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
    AND b.ends_at   <  timestamptz '2026-12-15 00:00+07'
    AND EXISTS (
          SELECT 1 FROM access_event a
          WHERE a.member_id   = b.member_id
            AND a.location_id = s.location_id
            AND a.occurred_at >= b.starts_at - interval '15 minutes'
            AND a.occurred_at <  b.ends_at)
) y;

-- Check: what the 15-minute grace period is worth on this data. It is the part of D1's Q4 definition
-- most easily got wrong, and if no booking depends on it, saying so is better than implying it works.
-- The number below counts bookings whose ONLY qualifying event falls in those 15 minutes before the
-- start. If it is 0, the grace period changes nothing here and we say that out loud.
SELECT 'Q4 check  bookings that the 15-minute grace period alone rescues' AS check;

SELECT count(*) AS rescued_only_by_the_grace_period
FROM booking b JOIN space s USING (space_id)
WHERE b.status = 'confirmed'
  AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
  AND b.ends_at   <  timestamptz '2026-12-15 00:00+07'
  AND EXISTS (SELECT 1 FROM access_event a
              WHERE a.member_id = b.member_id AND a.location_id = s.location_id
                AND a.occurred_at >= b.starts_at - interval '15 minutes'
                AND a.occurred_at <  b.starts_at)
  AND NOT EXISTS (SELECT 1 FROM access_event a
                  WHERE a.member_id = b.member_id AND a.location_id = s.location_id
                    AND a.occurred_at >= b.starts_at
                    AND a.occurred_at <  b.ends_at);

-- Check: what the location in the join is worth. Counting no-shows by member and time alone finds
-- fewer of them, because a member who was in another city's building during the booking looks checked
-- in. A tenth of these bookings are made away from home, but the member also has to have been inside
-- some building at that hour, so the two counts differ by far less than a tenth.
SELECT 'Q4 check  what the same query finds if the location is left out of the join' AS check;

SELECT strict.no_show AS no_shows_matching_member_location_and_time,
       loose.no_show  AS no_shows_matching_member_and_time_only,
       strict.no_show - loose.no_show AS bookings_the_looser_query_misses
FROM (
  SELECT count(*) AS no_show
  FROM booking b JOIN space s USING (space_id)
  WHERE b.status = 'confirmed'
    AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
    AND b.ends_at   <  timestamptz '2026-12-15 00:00+07'
    AND NOT EXISTS (
          SELECT 1 FROM access_event a
          WHERE a.member_id = b.member_id AND a.location_id = s.location_id
            AND a.occurred_at >= b.starts_at - interval '15 minutes'
            AND a.occurred_at <  b.ends_at)
) strict
CROSS JOIN (
  SELECT count(*) AS no_show
  FROM booking b
  WHERE b.status = 'confirmed'
    AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
    AND b.ends_at   <  timestamptz '2026-12-15 00:00+07'
    AND NOT EXISTS (
          SELECT 1 FROM access_event a
          WHERE a.member_id = b.member_id
            AND a.occurred_at >= b.starts_at - interval '15 minutes'
            AND a.occurred_at <  b.ends_at)
) loose;

-- =====================================================================================  Q5
-- Revenue per location, local currency and USD  (period -> location, local amount, USD)
-- Money received, which D1 §7.3 places at the location where it was received: a card payment at the
-- location of the booked space, a plan or top-up at the location that sold it. Each payment is
-- converted at the latest rate on or before its LOCAL payment date, because rates exist on weekdays
-- only and a Saturday payment has to look back to Friday.
SELECT 'Q5  revenue per location, 2026-09-21..2026-12-15' AS question;

WITH paid AS (
  SELECT p.payment_id, p.kind, p.amount_local, p.paid_at,
         COALESCE(p.location_id, sp.location_id) AS location_id
  FROM payment p
  LEFT JOIN booking b ON b.booking_id = p.booking_id
  LEFT JOIN space   sp ON sp.space_id = b.space_id
  WHERE p.paid_at >= timestamptz '2026-09-21 00:00+07'
    AND p.paid_at <  timestamptz '2026-12-15 00:00+07'
)
SELECT l.name AS location, l.currency_code,
       count(*) AS payments,
       sum(paid.amount_local) AS revenue_local,
       round(sum(paid.amount_local * r.usd_per_unit), 2) AS revenue_usd
FROM paid
JOIN location l USING (location_id)
CROSS JOIN LATERAL (
  SELECT x.usd_per_unit FROM exchange_rate x
  WHERE x.currency_code = l.currency_code
    AND x.rate_date <= (paid.paid_at AT TIME ZONE l.timezone)::date
  ORDER BY x.rate_date DESC LIMIT 1) AS r
GROUP BY l.location_id, l.name, l.currency_code
ORDER BY revenue_usd DESC;

-- Check: the same local totals with the rate join and without it, side by side. The last two columns
-- must be 0. A CROSS JOIN LATERAL silently drops a row when its subquery returns nothing, which here
-- would be a payment whose currency has no rate on or before that day, and the revenue would simply
-- come out lower with no error anywhere.
SELECT 'Q5 check  the same local totals, with no exchange rate in the query' AS check;

WITH no_rate AS (
  SELECT l.location_id, l.name, count(*) AS payments, sum(p.amount_local) AS revenue_local
  FROM payment p
  LEFT JOIN booking b ON b.booking_id = p.booking_id
  LEFT JOIN space  sp ON sp.space_id = b.space_id
  JOIN location l ON l.location_id = COALESCE(p.location_id, sp.location_id)
  WHERE p.paid_at >= timestamptz '2026-09-21 00:00+07'
    AND p.paid_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY l.location_id, l.name
), with_rate AS (
  SELECT l.location_id, count(*) AS payments, sum(p.amount_local) AS revenue_local
  FROM payment p
  LEFT JOIN booking b ON b.booking_id = p.booking_id
  LEFT JOIN space  sp ON sp.space_id = b.space_id
  JOIN location l ON l.location_id = COALESCE(p.location_id, sp.location_id)
  CROSS JOIN LATERAL (
    SELECT x.usd_per_unit FROM exchange_rate x
    WHERE x.currency_code = l.currency_code
      AND x.rate_date <= (p.paid_at AT TIME ZONE l.timezone)::date
    ORDER BY x.rate_date DESC LIMIT 1) AS r
  WHERE p.paid_at >= timestamptz '2026-09-21 00:00+07'
    AND p.paid_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY l.location_id
)
SELECT n.name AS location,
       n.payments AS payments_without_the_rate_join,
       w.payments AS payments_with_it,
       n.payments - w.payments AS payments_lost_to_the_join,
       n.revenue_local - w.revenue_local AS revenue_lost_to_the_join
FROM no_rate n JOIN with_rate w USING (location_id)
ORDER BY n.location_id;

-- Check: that every payment in the period reached a location and a rate.
-- payments_in_period must equal reached_a_location, and no_location and no_rate_on_or_before must be 0.
-- payments_outside_the_period reconciles the report against the table: a card payment is made when the
-- booking is created and a booking can be made up to 45 days ahead, so some payments sit before the
-- window and are rightly left out. 10,330 + 1,291 is the 11,621 rows in payment.
-- no_location can only ever read 0, because payment's CHECK and the NOT NULLs behind it leave no way to
-- insert a payment that reaches neither a location nor a booked space. It is here as the reconciliation
-- that 10,330 = 10,330, not as a test that could fail.
SELECT 'Q5 check  no payment lost on the way to a location or a rate' AS check;

SELECT count(*) AS payments_in_period,
       (SELECT count(*) FROM payment) - count(*) AS payments_outside_the_period,
       count(*) FILTER (WHERE location_id IS NOT NULL) AS reached_a_location,
       count(*) FILTER (WHERE location_id IS NULL)     AS no_location,
       count(*) FILTER (WHERE location_id IS NOT NULL AND NOT EXISTS (
         SELECT 1 FROM exchange_rate x JOIN location l2 ON l2.location_id = t.location_id
         WHERE x.currency_code = l2.currency_code
           AND x.rate_date <= (t.paid_at AT TIME ZONE l2.timezone)::date)) AS no_rate_on_or_before
FROM (
  SELECT p.paid_at, COALESCE(p.location_id, sp.location_id) AS location_id
  FROM payment p
  LEFT JOIN booking b ON b.booking_id = p.booking_id
  LEFT JOIN space  sp ON sp.space_id = b.space_id
  WHERE p.paid_at >= timestamptz '2026-09-21 00:00+07'
    AND p.paid_at <  timestamptz '2026-12-15 00:00+07'
) t;

-- Check: revenue by what was sold, which must add up to the same grand total in USD.
SELECT 'Q5 check  the same revenue split by payment kind' AS check;

WITH paid AS (
  SELECT p.kind, p.amount_local, p.paid_at, COALESCE(p.location_id, sp.location_id) AS location_id
  FROM payment p
  LEFT JOIN booking b ON b.booking_id = p.booking_id
  LEFT JOIN space  sp ON sp.space_id = b.space_id
  WHERE p.paid_at >= timestamptz '2026-09-21 00:00+07'
    AND p.paid_at <  timestamptz '2026-12-15 00:00+07'
)
, usd AS (
  SELECT paid.kind, paid.amount_local * r.usd_per_unit AS amount_usd
  FROM paid JOIN location l USING (location_id)
  CROSS JOIN LATERAL (
    SELECT x.usd_per_unit FROM exchange_rate x
    WHERE x.currency_code = l.currency_code
      AND x.rate_date <= (paid.paid_at AT TIME ZONE l.timezone)::date
    ORDER BY x.rate_date DESC LIMIT 1) AS r
)
SELECT kind, payments, revenue_usd FROM (
  SELECT kind, count(*) AS payments, round(sum(amount_usd), 2) AS revenue_usd, 1 AS ord
  FROM usd GROUP BY kind
  UNION ALL
  SELECT 'TOTAL (= Q5 revenue_usd added up)', count(*), round(sum(amount_usd), 2), 2 FROM usd
) t
ORDER BY ord, revenue_usd DESC;

-- =====================================================================================  Q6
-- Companies close to running out of credits  (-> company, balance, credits/day, days left)
-- Close = fewer than 7 days of credits left at the net spend of the last 30 days. Net, so the
-- refund of a cancelled booking gives its credits back and does not count as spend. A company that
-- spent nothing in those 30 days has no rate to divide by and is left out rather than called safe.
-- The 30 days end at the as-of date, never at now().
-- The balance is summed from the ledger up to that same instant, NOT taken from company.credit_balance.
-- company.credit_balance is the whole ledger, and the seed writes bookings five days past the as-of
-- date, so using it divides a 2026-12-20 balance by a 2026-11-15..12-15 spend rate. That is not a
-- detail: it put Company 235 and Company 097 in this answer at 5.6 and 5.7 days when their balances on
-- 2026-12-15 were 369 and 310, which is 15.1 and 16.8 days. Two of the three answers were wrong.
SELECT 'Q6  companies with under 7 days of credits left, at the 2026-11-15..12-15 net spend' AS question;

WITH balance_asof AS (
  SELECT company_id, sum(delta) AS balance
  FROM credit_transaction
  WHERE created_at < timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id
), spend AS (
  SELECT company_id, -sum(delta) / 30.0 AS per_day
  FROM credit_transaction
  WHERE kind IN ('booking', 'refund')
    AND created_at >= timestamptz '2026-12-15 00:00+07' - interval '30 days'
    AND created_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id
)
SELECT c.name AS company, b.balance,
       round(s.per_day, 1) AS credits_per_day,
       round(b.balance / s.per_day, 1) AS days_left
FROM company c
JOIN balance_asof b USING (company_id)
JOIN spend s USING (company_id)
WHERE s.per_day > 0
  AND b.balance < 7 * s.per_day
ORDER BY days_left, c.company_id;

-- Check: the raw movements behind each answer, and the two balances side by side. balance_at_asof is
-- what the answer divides; balance_whole_ledger is company.credit_balance, which includes the five days
-- the seed writes past the as-of date. The gap between the two columns is exactly the bug this query
-- used to have, so the check now shows the thing it failed to catch before.
SELECT 'Q6 check  the raw movements, and both balances side by side' AS check;

WITH balance_asof AS (
  SELECT company_id, sum(delta) AS balance
  FROM credit_transaction WHERE created_at < timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id
), spend AS (
  SELECT company_id,
         -sum(delta)                             AS net_spend_30d,
         count(*)                                AS movements,
         count(*) FILTER (WHERE kind = 'refund') AS refunds
  FROM credit_transaction
  WHERE kind IN ('booking', 'refund')
    AND created_at >= timestamptz '2026-12-15 00:00+07' - interval '30 days'
    AND created_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id
)
SELECT c.name AS company,
       b.balance AS balance_at_asof, c.credit_balance AS balance_whole_ledger,
       s.net_spend_30d, s.movements, s.refunds,
       round(s.net_spend_30d / 30.0, 1) AS per_day,
       round(b.balance / (s.net_spend_30d / 30.0), 1) AS days_left_recomputed
FROM company c
JOIN balance_asof b USING (company_id)
JOIN spend s USING (company_id)
WHERE s.net_spend_30d > 0
  AND b.balance * 30.0 < 7 * s.net_spend_30d
ORDER BY days_left_recomputed, c.company_id;

-- Check: how the 300 companies divide, so the answer above is a slice of a known whole and not a
-- query that happened to return a few rows. The counts must add up to 300. Two of the four groups match
-- nothing in this data, which is itself worth seeing: it says every company spent credits in the last
-- 30 days and none of them was refunded more than it spent.
SELECT 'Q6 check  all 300 companies, by whether Q6 can judge them' AS check;

WITH balance_asof AS (
  SELECT company_id, sum(delta) AS balance
  FROM credit_transaction WHERE created_at < timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id
), spend AS (
  SELECT company_id, -sum(delta) / 30.0 AS per_day
  FROM credit_transaction
  WHERE kind IN ('booking', 'refund')
    AND created_at >= timestamptz '2026-12-15 00:00+07' - interval '30 days'
    AND created_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY company_id
)
SELECT CASE
         WHEN s.per_day IS NULL  THEN 'no movements in the 30 days, left out'
         WHEN s.per_day <= 0     THEN 'refunds outweighed spend, left out'
         WHEN b.balance < 7 * s.per_day THEN 'under 7 days left, returned by Q6'
         ELSE 'more than 7 days left'
       END AS group_, count(*) AS companies
FROM company c
LEFT JOIN balance_asof b USING (company_id)
LEFT JOIN spend s USING (company_id)
GROUP BY 1 ORDER BY 2 DESC;

-- =====================================================================================  Q7
-- Most used amenities  (period -> amenity, booked hours)
-- Booked hours of the spaces that have the amenity. A room with a whiteboard and a projector counts
-- its hours towards both, so the column does not sum to the hours booked: one booking of that room
-- is use of every piece of equipment in it.
-- D1 assumption 5: a building amenity (shower, cafe, bike parking) has no usage signal in this data,
-- so it is listed per location below and not ranked. Nothing in the schema ties the two tables
-- together, and this query does not pretend otherwise.
-- rooms_with_it counts rooms, taken from space_amenity alone, so an inactive room still counts as
-- having its projector. of_those_booked_in_the_period is the smaller number the join can see, and the
-- gap between the two columns is the inactive rooms. Reading one number off a join that is filtered for
-- something else is how a file ends up printing 58 rooms in one place and 60 in another.
SELECT 'Q7  most used room equipment, by booked hours, 2026-09-21..2026-12-15' AS question;

SELECT a.name AS amenity,
       (SELECT count(*) FROM space_amenity sa2 WHERE sa2.amenity_id = a.amenity_id) AS rooms_with_it,
       count(DISTINCT sa.space_id) AS of_those_booked_in_the_period,
       count(*) AS bookings,
       round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1) AS booked_hours
FROM amenity a
JOIN space_amenity sa USING (amenity_id)
JOIN booking b ON b.space_id = sa.space_id
WHERE b.status = 'confirmed'
  AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
  AND b.starts_at <  timestamptz '2026-12-15 00:00+07'
GROUP BY a.amenity_id, a.name
ORDER BY booked_hours DESC;

SELECT 'Q7  building amenities, listed per location, not ranked (D1 assumption 5)' AS question;

SELECT a.name AS amenity, l.name AS offered_at
FROM amenity a
JOIN location_amenity la USING (amenity_id)
JOIN location l USING (location_id)
ORDER BY a.name, l.location_id;

-- Check: every meeting room has a whiteboard, so whiteboard hours must equal the booked hours of
-- all meeting rooms in the period. The two numbers below must be identical.
SELECT 'Q7 check  whiteboard hours against all meeting-room hours' AS check;

SELECT (SELECT round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1)
        FROM amenity a JOIN space_amenity sa USING (amenity_id) JOIN booking b ON b.space_id = sa.space_id
        WHERE a.name = 'whiteboard' AND b.status = 'confirmed'
          AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
          AND b.starts_at <  timestamptz '2026-12-15 00:00+07') AS whiteboard_hours,
       (SELECT round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1)
        FROM booking b JOIN space s USING (space_id)
        WHERE s.space_type = 'meeting_room' AND b.status = 'confirmed'
          AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
          AND b.starts_at <  timestamptz '2026-12-15 00:00+07') AS all_meeting_room_hours,
       (SELECT count(*) FROM space WHERE space_type = 'meeting_room') AS meeting_rooms,
       (SELECT count(*) FROM space s JOIN space_amenity sa USING (space_id) JOIN amenity a USING (amenity_id)
        WHERE a.name = 'whiteboard' AND s.space_type = 'meeting_room') AS of_those_with_a_whiteboard;

-- Check: the other three amenities, which the whiteboard check above does not cover. Each is fitted by
-- a capacity rule, so the rooms that have it can be counted a second way, from space alone, without
-- reading space_amenity at all. Every difference column must be 0. Without this, a projector seeded at
-- capacity >= 8 instead of >= 6 would change Q7's ranking and nothing in the file would disagree.
SELECT 'Q7 check  each amenity against the capacity rule, counted without space_amenity' AS check;

SELECT a.name AS amenity, r.rule,
       (SELECT count(*) FROM space_amenity sa WHERE sa.amenity_id = a.amenity_id) AS rooms_in_space_amenity,
       r.rooms_by_capacity_rule,
       (SELECT count(*) FROM space_amenity sa WHERE sa.amenity_id = a.amenity_id) - r.rooms_by_capacity_rule AS difference
FROM amenity a
JOIN (VALUES
       ('whiteboard',        'every meeting room',   (SELECT count(*) FROM space WHERE space_type = 'meeting_room')),
       ('projector',         'capacity >= 6',        (SELECT count(*) FROM space WHERE space_type = 'meeting_room' AND capacity >= 6)),
       ('conference phone',  'capacity >= 8',        (SELECT count(*) FROM space WHERE space_type = 'meeting_room' AND capacity >= 8)),
       ('video kit',         'capacity >= 12',       (SELECT count(*) FROM space WHERE space_type = 'meeting_room' AND capacity >= 12))
     ) AS r(name, rule, rooms_by_capacity_rule) ON r.name = a.name
ORDER BY r.rooms_by_capacity_rule DESC;

-- Check: why the amenity hours add up to more than the hours booked. A room with four pieces of
-- equipment counts its hours four times, so the column is not meant to sum to anything. This states
-- the ratio rather than leaving a reader to wonder whether 60,574 against 21,599 is a bug.
SELECT 'Q7 check  the double counting, stated' AS check;

SELECT (SELECT round(sum(h), 1) FROM (
          SELECT sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600 AS h
          FROM space_amenity sa JOIN booking b ON b.space_id = sa.space_id
          WHERE b.status = 'confirmed'
            AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
            AND b.starts_at <  timestamptz '2026-12-15 00:00+07'
          GROUP BY sa.amenity_id) x) AS sum_of_the_amenity_column,
       (SELECT round(sum(extract(epoch FROM b.ends_at - b.starts_at)) / 3600, 1)
        FROM booking b JOIN space s USING (space_id)
        WHERE s.space_type = 'meeting_room' AND b.status = 'confirmed'
          AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
          AND b.starts_at <  timestamptz '2026-12-15 00:00+07') AS hours_actually_booked,
       (SELECT round(avg(n), 2) FROM (SELECT count(*) AS n FROM space_amenity GROUP BY space_id) y)
         AS avg_amenities_per_booked_room;

-- =====================================================================================  Q8
-- Average booking length by room size  (period -> capacity, bookings, average minutes)
-- Confirmed meeting-room bookings, grouped by the room's capacity. Desks are out: they all seat one
-- person, so "by room size" would put every desk in one group and bury the rooms.
SELECT 'Q8  average booking length by room size, 2026-09-21..2026-12-15' AS question;

SELECT s.capacity AS room_size, count(*) AS bookings,
       round(avg(extract(epoch FROM b.ends_at - b.starts_at)) / 60) AS avg_minutes,
       min(extract(epoch FROM b.ends_at - b.starts_at) / 60)::int   AS min_minutes,
       max(extract(epoch FROM b.ends_at - b.starts_at) / 60)::int   AS max_minutes
FROM booking b JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room'
  AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
  AND b.starts_at <  timestamptz '2026-12-15 00:00+07'
GROUP BY s.capacity ORDER BY s.capacity;

-- Check: summing the group counts and re-averaging the group averages are both identities of GROUP BY,
-- so they are here only to show the arithmetic. The column that can actually fail is the last one: it
-- reaches the same bookings through space_amenity, counting bookings of rooms that have a whiteboard,
-- which every meeting room has. That path never touches space.space_type, so if Q8's scope filter were
-- wrong the two counts would part company.
SELECT 'Q8 check  the groups add up, and a count that arrives by another path agrees' AS check;

WITH g AS (
  SELECT s.capacity, count(*) AS n, avg(extract(epoch FROM b.ends_at - b.starts_at)) / 60 AS avg_min
  FROM booking b JOIN space s USING (space_id)
  WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room'
    AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
    AND b.starts_at <  timestamptz '2026-12-15 00:00+07'
  GROUP BY s.capacity
)
SELECT (SELECT sum(n) FROM g) AS bookings_in_the_groups,
       (SELECT count(*) FROM booking b JOIN space s USING (space_id)
        WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room'
          AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
          AND b.starts_at <  timestamptz '2026-12-15 00:00+07') AS bookings_in_the_table,
       (SELECT round(sum(n * avg_min) / sum(n), 2) FROM g) AS avg_minutes_from_the_groups,
       (SELECT round((avg(extract(epoch FROM b.ends_at - b.starts_at)) / 60)::numeric, 2)
        FROM booking b JOIN space s USING (space_id)
        WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room'
          AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
          AND b.starts_at <  timestamptz '2026-12-15 00:00+07') AS avg_minutes_in_one_go,
       (SELECT count(*) FROM booking b
        JOIN space_amenity sa ON sa.space_id = b.space_id
        JOIN amenity a USING (amenity_id)
        WHERE a.name = 'whiteboard' AND b.status = 'confirmed'
          AND b.starts_at >= timestamptz '2026-09-21 00:00+07'
          AND b.starts_at <  timestamptz '2026-12-15 00:00+07') AS same_count_via_space_amenity;

-- Check: what Q8 left out and why. Q8 answers "by room size", so desks are out: they all seat one, and
-- in one group they would outnumber the rooms three to one and drag the average to their own 5-hour
-- shape. Cancelled bookings are out because they never happened. This prints the whole period by space
-- type and status, so the 12,853 Q8 reports can be placed inside the 46,553 rows the table holds.
SELECT 'Q8 check  what Q8 leaves out, and how much of the table that is' AS check;

SELECT s.space_type, b.status,
       count(*) AS bookings,
       round(avg(extract(epoch FROM b.ends_at - b.starts_at)) / 60) AS avg_minutes,
       b.starts_at >= timestamptz '2026-12-15 00:00+07' AS after_the_period
FROM booking b JOIN space s USING (space_id)
GROUP BY s.space_type, b.status, 5
ORDER BY s.space_type, b.status, 5;
