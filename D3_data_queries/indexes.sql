-- DeskNest — D3 indexes.  Run after seed.sql.
--   psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/indexes.sql
-- Plain SQL, no psql backslash commands, so it also runs pasted into DBeaver.
--
-- Two indexes. Both were measured before they were kept, and a third was measured and thrown away.
-- The plans are in explain.out.txt and the reading of them is in D3-performance.md. D2-schema.sql
-- ships without any of these on purpose: the only indexes it creates are the ones keys and
-- constraints need, so D3 can show what each one here is worth on its own.

-- Q3, utilisation of each meeting room per week. D1 section 5 promised this one: "index on
-- (space, time)". Partial, because every row the query reads has status = 'confirmed'. Covering,
-- because the query wants nothing from the row except how long the booking was, so with ends_at
-- carried in the index almost no row needs the table: Heap Fetches: 23 of 4,728.
-- Pages touched fall from 2,929 to 108. Run time barely moves (3.801 ms to 3.309 ms) because at
-- 3,840 kB the whole table already sits in a 128 MB cache, so the pages it saves were free to read
-- anyway. Pages are the number that keeps meaning something once the table outgrows the cache.
CREATE INDEX booking_space_time_confirmed
  ON booking (space_id, starts_at) INCLUDE (ends_at) WHERE status = 'confirmed';

-- Q6, companies close to running out of credits. The query reads one month of the ledger, and the
-- scan it replaces had to look at all 39,201 rows to throw 27,574 of them away. 5.366 ms to
-- 1.593 ms, which is CPU saved on rows never examined, not pages saved: buffers go slightly up
-- (630 to 655) because a bitmap scan rechecks what it finds.
CREATE INDEX credit_tx_spend_time
  ON credit_transaction (created_at) WHERE kind IN ('booking', 'refund');

ANALYZE booking;
ANALYZE credit_transaction;

-- Measured and NOT created:
--   CREATE INDEX ON access_event (member_id, location_id, occurred_at);
-- It is the right shape for Q4's "did this member ever show up" test and it costs 5,392 kB, and it
-- it does not earn that. On the report over the whole period the planner refuses it and scans anyway
-- (63.295 ms without it, 57.720 ms with it sitting there unused; both run the same Seq Scan, so the
-- gap is run-to-run noise). Scoped to one location and one
-- week the planner does take it, and there it helped: 3.995 ms against 11.372 ms. An earlier pair of
-- single runs of that same scoped query came out the other way round, 31.3 ms with against 19.5 ms
-- without, which is what a 10 MB table tells you when the answer depends on what the cache happens
-- to hold. So: 5,392 kB, half the size of the table it indexes, to take a weekly report from under
-- 10 ms to under 4 ms. D1 section 5 expects access_event to reach 4.4 M rows a year. This is the
-- first index to add back when it does, and the measurement to repeat then.
