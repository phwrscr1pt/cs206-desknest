#!/usr/bin/env bash
# DeskNest live demo, step 0: a fresh database, built from the repository, BEFORE the presentation.
# Run from the repository root:  bash D7_slides/demo/0-prepare.sh
# Needs Docker and psql. Starts (or restarts) one container, desknest-demo, on 127.0.0.1:55432, set to
# Bangkok time so every timestamp prints as +07. Rebuilding is also the reset: the two-session demo
# commits a booking and the ledger is append-only, so a rehearsal starts from a rebuild.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
N=desknest-demo
docker rm -f "$N" >/dev/null 2>&1 || true
docker run -d --rm --name "$N" -p 127.0.0.1:55432:5432 -e POSTGRES_PASSWORD=demo postgres:17 \
       -c timezone=Asia/Bangkok >/dev/null
until docker exec "$N" pg_isready -U postgres -q 2>/dev/null; do sleep 1; done; sleep 1
export PGHOST=127.0.0.1 PGPORT=55432 PGUSER=postgres PGPASSWORD=demo
createdb desknest
start=$(date +%s)
for f in D2_schema/D2-schema.sql D3_data_queries/seed.sql D3_data_queries/indexes.sql D2_schema/D2-access.sql; do
    psql -X -q -d desknest -v ON_ERROR_STOP=1 -f "$ROOT/$f" > /dev/null
done
echo "built from empty in $(( $(date +%s) - start )) s:"
psql -X -d desknest -c "SELECT (SELECT count(*) FROM booking) AS bookings, (SELECT count(*) FROM credit_transaction) AS ledger_rows, (SELECT count(*) FROM access_event) AS door_and_wifi_events, current_setting('TimeZone') AS time_zone"
echo
echo "Open two terminals, each with:"
echo "  export PGHOST=127.0.0.1 PGPORT=55432 PGUSER=postgres PGPASSWORD=demo; psql -X -d desknest"
