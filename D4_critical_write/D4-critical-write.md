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
by card, so `WHERE m.company_id IS NOT NULL` leaves them no debit row. We checked it: booking
for Cara, the individual in the fixture, wrote 1 booking, 0 debits, and left the balance at 20.

## The test

`bash run.sh` on PostgreSQL 17.12. It builds a fixture of 2 meeting rooms at 10 credits an hour
and one company, Acme Co, holding exactly 20 credits, then runs the write from two sessions at
once, four times. Each session prints its backend pid and `clock_timestamp()`, and a third
session asks `pg_blocking_pids()` who is waiting on whom. Recorded run: `two-session-test.out.txt`.

The fixture is deliberately tiny. D3's seed has 46,553 bookings, which is the right size for
measuring a query and the wrong size for reading a race.

### Test 1. Two members, the same room, overlapping times

Each booking is one hour, so 10 credits: Acme can afford both, and only the room can refuse one.

```
OBSERVER | 66263 | Lock | transactionid | waiting_on {66262}
A | 66262 | 10:48:26.983 | begins
A | 66262 | 10:48:29.988 | committed
B | 66263 | 10:48:27.985 | begins
ERROR: conflicting key value violates exclusion constraint "booking_no_overlap"
B | 66263 | 10:48:29.989 | committed
  confirmed_bookings 1 | acme_credits 10 | ledger_sum 10 | debits 1
```

B did not fail on arrival. It asked at 10:48:27.985, waited while A held the transaction, and
was refused at 10:48:29.989, one millisecond after A committed. The observer names the pair:
66263 waiting on 66262. Exactly one booking exists and exactly one debit was charged.

### Test 2. Two members, different rooms, 20 credits each

The room rule allows both, so this time only the balance can refuse one.

```
OBSERVER | 66289 | Lock | transactionid | waiting_on {66291}
B | 66289 | 10:48:31.187 | begins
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
A | 66334 | has Room 8A, now asks for 8B
B | 66333 | has Room 8B, now asks for 8A
ERROR: deadlock detected
DETAIL: Process 66334 waits for ShareLock on transaction 1681; blocked by process 66333.
        Process 66333 waits for ShareLock on transaction 1682; blocked by process 66334.
CONTEXT: while checking exclusion constraint on tuple (0,1) in relation "booking"
  confirmed_bookings 2
```

A real deadlock, and the CONTEXT line says where: **while checking the exclusion constraint**,
not on a `company` row at all. Postgres detected the cycle in about a second, cancelled one
transaction, and let the other finish, which is why 2 bookings survive. Which session loses is
not fixed: on the previous run it was B, on this one A.

Two things follow. The critical write as it stands cannot deadlock, because one booking takes one
range lock and one `company` row lock, so two sessions always queue on the same row rather than
forming a cycle. And the moment anyone writes a feature that books several rooms in one
transaction, an offsite that takes a whole floor, it can. The fix is the one from the S5 lab:
sort the rooms by `space_id` and insert them in that order, so a cycle has no shape to take.

## What this does not cover

The test runs two sessions, not twenty, and it forces the interleaving with `pg_sleep` rather
than finding it by load. It shows that the rules hold when two writers collide, not how the
system behaves at its peak, which D1 §5 puts under 10 writes a second.

The sessions write to one terminal, so their lines interleave by whichever flushed first. The
timestamps, not the order on the page, are the sequence.
