-- Session B books the same two rooms in the OPPOSITE order: 8B first, then 8A.
BEGIN;
INSERT INTO booking (space_id, member_id, starts_at, ends_at)
VALUES (2, 2, timestamptz '2026-12-19 10:30+07', timestamptz '2026-12-19 11:30+07');
SELECT 'B' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'has Room 8B, now asks for 8A' AS doing;
SELECT pg_sleep(1);
INSERT INTO booking (space_id, member_id, starts_at, ends_at)
VALUES (1, 2, timestamptz '2026-12-19 10:30+07', timestamptz '2026-12-19 11:30+07');
COMMIT;
SELECT 'B' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'committed both' AS doing;
