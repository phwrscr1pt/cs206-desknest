-- Where ADR-1's sizes come from. Run after D3's seed.sql, on the same database:
--   psql -d desknest -f D5_adr/table-sizes.sql
-- Plain SQL, no psql backslash commands, so it runs pasted into DBeaver too.
SET TimeZone = 'UTC';

SELECT 'the table sizes ADR-1 is sized from' AS measured;

SELECT relname AS table_name, n_live_tup AS rows,
       pg_size_pretty(pg_total_relation_size(relid)) AS size_with_indexes,
       (pg_total_relation_size(relid) / GREATEST(n_live_tup, 1)) AS bytes_per_row
FROM pg_stat_user_tables WHERE n_live_tup > 0
ORDER BY pg_total_relation_size(relid) DESC;

SELECT pg_size_pretty(pg_database_size(current_database())) AS whole_database;

-- The cache the growth in ADR-1 is measured against.
SELECT name, setting, unit FROM pg_settings WHERE name = 'shared_buffers';
