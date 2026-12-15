-- Session A books Room 8A then Room 8B, in that order, in ONE transaction.
BEGIN;
INSERT INTO booking (space_id, member_id, starts_at, ends_at)
VALUES (1, 1, timestamptz '2026-12-19 10:00+07', timestamptz '2026-12-19 11:00+07');
SELECT 'A' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'has Room 8A, now asks for 8B' AS doing;
SELECT pg_sleep(1);
INSERT INTO booking (space_id, member_id, starts_at, ends_at)
VALUES (2, 1, timestamptz '2026-12-19 10:00+07', timestamptz '2026-12-19 11:00+07');
COMMIT;
SELECT 'A' AS s, pg_backend_pid() AS pid, clock_timestamp()::time(3) AS at, 'committed both' AS doing;
