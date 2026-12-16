#!/usr/bin/env bash
# How long it takes to build the whole database from nothing. Three runs, because the first pays for
# a cold filesystem cache. Needs a PostgreSQL 17 you can create a database on; set PGHOST etc first.
#   bash D3_data_queries/build-timing.sh > D3_data_queries/build-timing.out.txt
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
DB=dn_build_timing
echo "$(psql -At -d postgres -c 'select version()')"
echo
printf '%-6s %8s %8s %8s %8s\n' run schema seed indexes total
for r in 1 2 3; do
    dropdb --if-exists "$DB" 2>/dev/null; createdb "$DB"
    s0=$(date +%s.%N); psql -q -d "$DB" -v ON_ERROR_STOP=1 -f "$HERE/../D2_schema/D2-schema.sql"
    s1=$(date +%s.%N); psql -q -d "$DB" -v ON_ERROR_STOP=1 -f "$HERE/seed.sql"    > /dev/null
    s2=$(date +%s.%N); psql -q -d "$DB" -v ON_ERROR_STOP=1 -f "$HERE/indexes.sql" > /dev/null
    s3=$(date +%s.%N)
    awk -v r="$r" -v a="$s0" -v b="$s1" -v c="$s2" -v d="$s3" \
        'BEGIN { printf "%-6s %7.1fs %7.1fs %7.1fs %7.1fs\n", r, b-a, c-b, d-c, d-a }'
done
echo
echo "rows built: $(psql -At -d "$DB" -c 'select count(*) from booking') bookings, $(psql -At -d "$DB" -c 'select count(*) from access_event') access events"
dropdb "$DB"
echo "(database dropped)"
