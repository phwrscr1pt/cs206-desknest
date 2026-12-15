-- Where ADR-2's Q7 timing comes from. Run after D3's seed.sql and indexes.sql:
--   psql -d desknest -f D5_adr/q7-timing.sql
-- Three runs, because the first one pays for a cold cache. Plain SQL, no backslash commands.
SET TimeZone = 'UTC';

SELECT 'Q7 run 1' AS run;
EXPLAIN (ANALYZE, BUFFERS)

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

SELECT 'Q7 run 2' AS run;
EXPLAIN (ANALYZE, BUFFERS)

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

SELECT 'Q7 run 3' AS run;
EXPLAIN (ANALYZE, BUFFERS)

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

