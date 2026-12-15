#!/usr/bin/env bash
# D4  Runs the critical write from two sessions at the same time: tests 1 and 2. Test 3 is one
# session, as is test 0. Tests 4 and 5 are about deadlock. Test 5 needs
# pgbench and is skipped when it is not installed.
# Re-run it with:  bash run.sh > two-session-test.out.txt 2>&1
# It needs psql and a Postgres it may create a database called d4 in. It touches nothing else.
set -u
: "${PGHOST:=127.0.0.1}" "${PGPORT:=55432}" "${PGUSER:=postgres}"
export PGHOST PGPORT PGUSER
HERE="$(cd "$(dirname "$0")" && pwd)"

reset_db () {
    dropdb --if-exists d4 2>/dev/null
    createdb d4
    psql -q -d d4 -v ON_ERROR_STOP=1 -f "$HERE/../D2_schema/D2-schema.sql"
    psql -q -d d4 -v ON_ERROR_STOP=1 -f "$HERE/fixture.sql" > /dev/null
}

state () {
    psql -d d4 -c "SELECT (SELECT count(*) FROM booking WHERE status = 'confirmed') AS confirmed_bookings,
                          (SELECT credit_balance FROM company WHERE company_id = 1) AS acme_credits,
                          (SELECT COALESCE(sum(delta), 0) FROM credit_transaction) AS ledger_sum,
                          (SELECT count(*) FROM credit_transaction WHERE kind = 'booking') AS debits"
}

echo "=============================================================================="
echo " D4  the critical write under concurrency"
echo " $(psql -At -d postgres -c 'SELECT version()')"
echo " Fixture: 2 meeting rooms at 10 credits an hour, Acme Co holding exactly 20 credits."
echo "=============================================================================="

# ------------------------------------------------- 0. the branch, before any race
echo
echo "### TEST 0  One session. An individual member (company_id IS NULL) pays by card, so the"
echo "### WHERE clause in the write must leave them no debit row and no balance change."
reset_db
psql -d d4 -v space=1 -v member=3 -v starts='2026-12-18 09:00+07' -v ends='2026-12-18 10:00+07' -v hold=0 -f "$HERE/session-a.sql" 2>&1 | sed 's/^/  /'
echo "  --- must read 1 booking, 0 debits, and the balance untouched at 20:"
state | sed 's/^/  /'

# ---------------------------------------------------------------- 1. the room
echo
echo "### TEST 1  Two members ask for the same room at overlapping times."
echo "### Each booking is 1 hour, so 10 credits: Acme can afford both. Only the room can refuse one."
reset_db
psql -d d4 -v space=1 -v member=1 -v starts='2026-12-18 10:00+07' -v ends='2026-12-18 11:00+07' -v hold=3 -f "$HERE/session-a.sql" 2>&1 | sed 's/^/  /' &
psql -d d4 -v space=1 -v member=2 -v starts='2026-12-18 10:30+07' -v ends='2026-12-18 11:30+07' -v wait=1 -f "$HERE/session-b.sql" 2>&1 | sed 's/^/  /' &
psql -q -d d4 -c "SELECT pg_sleep(2)" -c "SELECT 'OBSERVER' AS s, pid, wait_event_type, wait_event, pg_blocking_pids(pid) AS waiting_on
                  FROM pg_stat_activity WHERE datname = 'd4' AND cardinality(pg_blocking_pids(pid)) > 0" 2>&1 | sed 's/^/  /'
wait
echo "  --- after both sessions finished:"
state | sed 's/^/  /'

# ------------------------------------------------------------- 2. the credits
echo
echo "### TEST 2  Two members ask for DIFFERENT rooms, 2 hours each, so 20 credits each."
echo "### The room rule allows both. Acme has 20 credits, so only the balance can refuse one."
reset_db
psql -d d4 -v space=1 -v member=1 -v starts='2026-12-18 13:00+07' -v ends='2026-12-18 15:00+07' -v hold=3 -f "$HERE/session-a.sql" 2>&1 | sed 's/^/  /' &
psql -d d4 -v space=2 -v member=2 -v starts='2026-12-18 13:00+07' -v ends='2026-12-18 15:00+07' -v wait=1 -f "$HERE/session-b.sql" 2>&1 | sed 's/^/  /' &
psql -q -d d4 -c "SELECT pg_sleep(2)" -c "SELECT 'OBSERVER' AS s, pid, wait_event_type, wait_event, pg_blocking_pids(pid) AS waiting_on
                  FROM pg_stat_activity WHERE datname = 'd4' AND cardinality(pg_blocking_pids(pid)) > 0" 2>&1 | sed 's/^/  /'
wait
echo "  --- after both sessions finished:"
state | sed 's/^/  /'

# -------------------------------------------------- 3. the room AND the credits
echo
echo "### TEST 3  One session, free room, not enough credits. The point of the transaction:"
echo "### the booking must roll back with the debit, or the room is held and never paid for."
reset_db
psql -q -d d4 -c "SELECT 'before' AS when_, credit_balance FROM company WHERE company_id = 1" | sed 's/^/  /'
psql -d d4 -v ON_ERROR_STOP=0 -f "$HERE/test3-rollback.sql" 2>&1 | sed 's/^/  /'
echo "  --- the room must still be free, and the balance untouched:"
state | sed 's/^/  /'
psql -d d4 -c "SELECT count(*) AS bookings_of_room_8A FROM booking WHERE space_id = 1" | sed 's/^/  /'

# ------------------------------------------------------------- 4. the deadlock
echo
echo "### TEST 4  Can the wallet deadlock from session 5 happen here? Two sessions each book TWO"
echo "### rooms in one transaction, in opposite order. Nothing in the app does this today."
reset_db
psql -q -d d4 -c "INSERT INTO credit_transaction (company_id, kind, delta) VALUES (1, 'top_up', 200)" > /dev/null
psql -d d4 -f "$HERE/test4-deadlock-a.sql" 2>&1 | sed 's/^/  /' &
psql -d d4 -f "$HERE/test4-deadlock-b.sql" 2>&1 | sed 's/^/  /' &
wait
echo "  --- after both sessions finished:"
state | sed 's/^/  /'

# ------------------------------------------------- 5. deadlock, without two rooms
echo
echo "### TEST 5  And can two PLAIN single-booking writes deadlock, with no multi-room transaction?"
echo "### D4-critical-write.md first said no. Postgres writes the index entry before it runs the"
echo "### exclusion check, so two sessions can each wait on the other inside that window. It is a"
echo "### race, so this one hammers instead of staging the interleaving with pg_sleep."
if command -v pgbench > /dev/null; then
    reset_db
    psql -q -d d4 -c "INSERT INTO credit_transaction (company_id, kind, delta) VALUES (1, 'top_up', 1000000)" > /dev/null
    psql -q -d d4 -v ON_ERROR_STOP=1 -f "$HERE/test5-deadlock-race.sql"
    echo "  deadlocks before: $(psql -At -d d4 -c "SELECT deadlocks FROM pg_stat_database WHERE datname = 'd4'")"
    pgbench -d d4 -f "$HERE/test5-pgbench.sql" -c 12 -j 6 -T 20 -n 2>&1 | grep -E "actually processed|^tps" | sed 's/^/  /'
    echo "  deadlocks after:  $(psql -At -d d4 -c "SELECT deadlocks FROM pg_stat_database WHERE datname = 'd4'")"
    echo "  bookings that survived, of 30 slots: $(psql -At -d d4 -c "SELECT count(*) FROM booking WHERE starts_at >= timestamptz '2029-01-01 00:00+07'")"
    echo "  (the 90-minute bookings overlap their neighbours, so about half the slots can ever be taken)"
else
    echo "  SKIPPED: pgbench is not installed."
fi

dropdb --if-exists d4 2>/dev/null
echo
echo "=============================================================================="
echo " done. Database d4 dropped."
