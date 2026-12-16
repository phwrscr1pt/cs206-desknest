-- DeskNest — D3 checks.  What the seed claims, proved against the data it wrote.
--   psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/checks.sql
-- The seven invariants must all read 0. The counts below them are not pass/fail: they are the
-- answer to "does the data contain the cases the schema allows", which is what makes the eight
-- questions worth asking. Recorded output: D3_data_queries/checks.out.txt
-- Plain SQL, no psql backslash commands, so it also runs pasted into DBeaver.

-- Every number in this first result must be 0.
SELECT 'balance <> ledger sum' AS invariant, count(*) AS rows FROM company c
  WHERE c.credit_balance <> (SELECT COALESCE(sum(delta),0) FROM credit_transaction ct WHERE ct.company_id = c.company_id)
UNION ALL SELECT 'company credit below zero', count(*) FROM company WHERE credit_balance < 0
UNION ALL SELECT 'booking outside opening hours', count(*)
  FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
  WHERE (b.starts_at AT TIME ZONE l.timezone)::date <> (b.ends_at AT TIME ZONE l.timezone)::date   -- overnight
     OR (b.starts_at AT TIME ZONE l.timezone)::time < l.opens_at
     OR (b.ends_at   AT TIME ZONE l.timezone)::time > l.closes_at
UNION ALL SELECT 'two confirmed bookings overlap', count(*)
  FROM booking a JOIN booking b ON a.space_id = b.space_id AND a.booking_id < b.booking_id
   AND a.status = 'confirmed' AND b.status = 'confirmed'
   AND tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(b.starts_at, b.ends_at, '[)')
UNION ALL SELECT 'booking on an inactive space', count(*)
  FROM booking b JOIN space s USING (space_id) WHERE NOT s.is_active
UNION ALL SELECT 'payment with no rate on or before its day', count(*)
  FROM payment p LEFT JOIN booking b ON b.booking_id = p.booking_id LEFT JOIN space sp ON sp.space_id = b.space_id
  JOIN location l ON l.location_id = COALESCE(p.location_id, sp.location_id)
  WHERE NOT EXISTS (SELECT 1 FROM exchange_rate x WHERE x.currency_code = l.currency_code
                      AND x.rate_date <= (p.paid_at AT TIME ZONE l.timezone)::date)
UNION ALL SELECT 'access event at the wrong location for its space', count(*)
  FROM access_event e JOIN space s ON s.space_id = e.space_id WHERE s.location_id <> e.location_id;

SELECT 'row counts' AS section, (SELECT count(*) FROM booking) AS booking, (SELECT count(*) FROM access_event) AS access_event,
       (SELECT count(*) FROM credit_transaction) AS credit_transaction, (SELECT count(*) FROM payment) AS payment,
       (SELECT count(*) FROM member) AS member, (SELECT count(*) FROM space) AS space;

SELECT 'window' AS section, min((starts_at AT TIME ZONE 'Asia/Bangkok')::date)::text || ' .. '
       || max((starts_at AT TIME ZONE 'Asia/Bangkok')::date)::text AS local_span,
       count(DISTINCT (starts_at AT TIME ZONE 'Asia/Bangkok')::date) AS days,
       count(*) FILTER (WHERE starts_at > timestamptz '2026-12-15 00:00+07') AS after_the_asof_date
FROM booking;

-- How full the spaces are: the number the scale was chosen from.
SELECT s.space_type, count(*) AS confirmed_bookings,
       round(avg(extract(epoch FROM b.ends_at - b.starts_at) / 3600), 2) AS avg_hours,
       round(100.0 * sum(extract(epoch FROM b.ends_at - b.starts_at) / 3600)
             / (count(DISTINCT s.space_id) * 65 * 12), 1) AS pct_of_working_day_hours
FROM booking b JOIN space s USING (space_id) JOIN location l USING (location_id)
WHERE b.status = 'confirmed' AND extract(isodow FROM b.starts_at AT TIME ZONE l.timezone) < 6
GROUP BY 1 ORDER BY 1;

-- Does the data contain the cases the schema allows?
SELECT 'coverage' AS section, (SELECT count(*) FROM access_event WHERE source = 'wifi') AS wifi_events,
       (SELECT count(*) FROM access_event WHERE space_id IS NOT NULL)            AS room_door_events,
       (SELECT count(DISTINCT kind) FROM credit_transaction)                     AS credit_kinds_of_5,
       (SELECT count(DISTINCT kind) FROM payment)                                AS payment_kinds_of_3,
       (SELECT count(*) FROM space WHERE NOT is_active)                          AS inactive_spaces,
       (SELECT count(DISTINCT usd_per_unit) FROM exchange_rate WHERE currency_code = 'THB') AS distinct_thb_rates,
       (SELECT count(*) FROM booking WHERE status = 'cancelled')                 AS cancelled_bookings,
       (SELECT count(*) FROM member WHERE company_id IS NULL)                    AS individual_members;

-- Booking length by room size: Q8 has something to find.
SELECT s.capacity, count(*) AS bookings, round(avg(extract(epoch FROM b.ends_at - b.starts_at)) / 60) AS avg_minutes
FROM booking b JOIN space s USING (space_id)
WHERE b.status = 'confirmed' AND s.space_type = 'meeting_room'
GROUP BY 1 ORDER BY 1;

-- Bookings made away from the member's home location: Q4 joins on the space, not the member.
SELECT round(100.0 * count(*) FILTER (WHERE m.home_location_id <> s.location_id) / count(*), 1) AS pct_away_from_home
FROM booking b JOIN member m USING (member_id) JOIN space s USING (space_id);
