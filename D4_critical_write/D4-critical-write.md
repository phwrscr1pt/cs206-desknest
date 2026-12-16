# D4. The critical write

Case 7 names two things that must never go wrong at the same moment: *"a meeting room is never
double-booked, and company credits never go negative."*

We treat them as one operation. A booking that holds a room without paying for it is the same
bug as one that is paid for twice, so the room and the credits move together or not at all.

## What the operation is

`critical-write.sql`. It is one statement. A data-modifying CTE inserts the booking and hands
its `booking_id` straight to the insert that charges the company, so there is no instant at
which a booking exists without its debit. `BEGIN` and `COMMIT` are written around it because
that is how the application sends it, and because test 3 below is about what the rollback does.

Nothing in it locks a row by hand. Both guarantees are already in `D2_schema/D2-schema.sql`:

| | enforced by |
|---|---|
| a room is never double-booked | `booking_no_overlap`, an `EXCLUDE USING gist` on `(space_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&) WHERE status = 'confirmed'` |
| credits never go negative | `CHECK (credit_balance >= 0)` on `company`, moved by trigger `credit_tx_apply` on every ledger row |

A `SELECT ... FOR UPDATE` before the insert would add a second place to get this wrong without
adding a guarantee, because the constraint is checked whether or not the application remembers
to lock first.

One branch the arithmetic needs: a member whose `company_id` is NULL is an individual and pays
by card, so `WHERE m.company_id IS NOT NULL` leaves them no debit row. Test 0 below is that
branch, booked for Cara, the individual in the fixture: 1 booking, 0 debits, balance untouched
at 20.

## The test

`bash run.sh` on PostgreSQL 17.12. It builds a fixture of 2 meeting rooms at 10 credits an hour
and one company, Acme Co, holding exactly 20 credits, then runs six tests. Tests 1 and 2 run the
critical write from two sessions at once, each printing its backend pid and `clock_timestamp()`,
with a third session asking `pg_blocking_pids()` who is waiting on whom. Test 3 is one session,
because it is about what rolls back. Tests 4 and 5 are about deadlock, and test 5 writes bare
booking inserts rather than the whole critical write, because the credit half plays no part in
the race it is looking for. Recorded run: `two-session-test.out.txt`.

The fixture is deliberately tiny. D3's seed has 46,553 bookings, which is the right size for
measuring a query and the wrong size for reading a race.

### Test 0. An individual member, so no debit

```
A | 72577 | 11:20:06.497 | begins
A | 72577 | 11:20:06.499 | committed
  confirmed_bookings 1 | acme_credits 20 | ledger_sum 20 | debits 0
```

One session, no race. It is here because the `WHERE` clause is the one piece of the write that
decides whether a row is written at all, and every other test uses a member who has a company.

### Test 1. Two members, the same room, overlapping times

Each booking is one hour, so 10 credits: Acme can afford both, and only the room can refuse one.

```
OBSERVER | 72598 | Lock | transactionid | waiting_on {72596}
A | 72596 | 11:20:06.692 | begins
A | 72596 | 11:20:09.696 | committed
B | 72598 | 11:20:07.694 | begins
ERROR: conflicting key value violates exclusion constraint "booking_no_overlap"
B | 72598 | 11:20:09.697 | committed
  confirmed_bookings 1 | acme_credits 10 | ledger_sum 10 | debits 1
```

B did not fail on arrival. It asked at 11:20:07.694, waited while A held the transaction, and
was refused at 11:20:09.697, one millisecond after A committed. The observer names the pair:
72598 waiting on 72596. Exactly one booking exists and exactly one debit was charged.

B's last line says `committed`, and it did not. That line is the `SELECT` after `COMMIT` in
`session-b.sql`, and in an aborted transaction block `COMMIT` rolls back instead, so what the
word marks is when B finished, not what it did. The booking count on the line below is the
answer: one, not two.

### Test 2. Two members, different rooms, 20 credits each

The room rule allows both, so this time only the balance can refuse one.

```
OBSERVER | 72627 | Lock | transactionid | waiting_on {72625}
B | 72627 | 11:20:10.908 | begins
ERROR: new row for relation "company" violates check constraint "company_credit_balance_check"
DETAIL: Failing row contains (1, Acme Co, -20, ...)
  confirmed_bookings 1 | acme_credits 0 | ledger_sum 0 | debits 1
```

The DETAIL line is the useful part: the balance Postgres refused to store was `-20`. B waited on
the same `company` row that A's trigger had locked, which is why the second deduction cannot read
a balance that is about to change.

### Test 3. The room is free, the credits are not enough

This is the one that shows why both halves are in one statement. The booking is 3 hours, so 30
credits, against a balance of 20.

```
BEGIN
ERROR: new row for relation "company" violates check constraint "company_credit_balance_check"
DETAIL: Failing row contains (1, Acme Co, -10, ...)
ROLLBACK
  confirmed_bookings 0 | acme_credits 20 | ledger_sum 20 | debits 0
  bookings_of_room_8A 0
```

Room 8A has zero bookings afterwards and the balance is untouched at 20. Had the booking been
committed on its own, the room would now be held by a booking nobody paid for, and someone would
have to find it and release it by hand.

### Test 4. Can the wallet deadlock from session 5 happen here?

Session 5's example was Ploy and Mark sending each other money at the same second, each
transaction locking one row and waiting for the other. Our notes said that shape could not form
in this schema, because no operation touches two `company` rows. Measuring it showed that was
the wrong place to look.

Two sessions, each booking two rooms in one transaction, in opposite order:

```
A | 72670 | has Room 8A, now asks for 8B
B | 72671 | has Room 8B, now asks for 8A
ERROR: deadlock detected
DETAIL: Process 72670 waits for ShareLock on transaction 31114; blocked by process 72671.
        Process 72671 waits for ShareLock on transaction 31113; blocked by process 72670.
CONTEXT: while checking exclusion constraint on tuple (0,1) in relation "booking"
  confirmed_bookings 2
```

A real deadlock, and the CONTEXT line says where: **while checking the exclusion constraint**,
not on a `company` row at all. Postgres detected the cycle in about a second, cancelled one
transaction, and let the other finish, which is why 2 bookings survive. Which session loses is
not fixed: on the previous run it was B, on this one A.

So the deadlock is real, and it sits in a different place from the one session 5 showed. A
feature that books several rooms in one transaction, an offsite taking a whole floor, should
insert them sorted by `space_id`, which is the S5 lab's own fix and removes this cycle.

We also wrote here that one booking per transaction could not deadlock at all, because it takes
one range lock and one `company` row lock, so two sessions queue on the same row instead of
forming a cycle. Test 5 shows that is wrong.

### Test 5. Two plain bookings, no multi-room transaction

Postgres writes the index entry for a new booking and then runs the exclusion check. If two
sessions both write their entry before either checks, each finds the other's and waits for it,
and that is a cycle with one insert apiece. It needs them inside that window together, so
`pg_sleep` cannot stage it. This test hammers instead: 12 clients picking from 30 overlapping
90-minute slots in one room, for 20 seconds.

```
  deadlocks before: 0
  number of transactions actually processed: 5311
  deadlocks after:  29
  bookings that survived, of 30 slots: 13
```

29 deadlocks in 5,311 attempts, counted by `pg_stat_database.deadlocks` from a zero it was
reset to by rebuilding the database. An earlier run of the same test gave 25 in 5,427, so the
rate is about one in 200 and not a fixed number. So a single-booking write can deadlock, and the claim we
had written above it was wrong. It costs nothing in correctness, because Postgres cancels one
side and the room still ends up with one booking, but it means **the application has to retry
on SQLSTATE 40P01**, not only on the overlap error. Without that retry, one booking in about
two hundred fails for a reason the member cannot see and a second attempt would fix.

Re-running `run.sh` writes new pids, timestamps and deadlock counts. The ones quoted here are
from the run in `two-session-test.out.txt` beside it.

That run is from 15 Dec. On 16 Dec D2 gained an opening-hours trigger, and `run.sh` was run again on
PostgreSQL 17.12 in Docker: tests 1 to 3 gave the same results; in test 4 the other session was the
one cancelled, which varies from run to run; test 5 gave 38 deadlocks in 6,727 attempts and 13 of 30
slots. Test 5's slots run round the clock, so `test5-deadlock-race.sql` turns the trigger off for its
own database and says why; tests 1 to 4 run with it on.

13 of 30 slots were taken, which is what the fixture allows: a 90-minute booking on the hour
overlaps its neighbour, so only about half the slots can be held at once.

This test needs `pgbench`. `run.sh` skips it and says so when it is not installed.

## What this does not cover

Tests 1 to 4 run two sessions, not twenty, and force the interleaving with `pg_sleep`. They show
that the rules hold when two writers collide, not how the system behaves at its peak, which
D1 §5 puts under 10 writes a second. Test 5 is the one that came from load, and 12 clients on
one room is still far above anything D1 predicts.

The sessions write to one terminal, so their lines interleave by whichever flushed first. The
timestamps, not the order on the page, are the sequence.
