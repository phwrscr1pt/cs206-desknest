# Defence notes: the questions she said she would ask

Not a slide. The topics she named out loud in class, each with a short answer and the DeskNest
example to follow it with. Every number here comes from a file in this repo.

## Transaction

Her own words in session 5: a transaction is a group of statements that the database treats as one.
All of them happen or none do. The example she used was placing an order: insert the order, insert the
items, insert the payment, update the promo usage. If the payment is stored and the order is not, the
customer paid for nothing, so the four writes have to happen together or not at all.

In DeskNest, the booking that spends credits is that group: insert the `booking`, insert the matching
row in `credit_transaction`. The trigger `credit_tx_apply` updates `company.credit_balance` inside the
same transaction, so if the balance would go below zero the CHECK fails and the booking is rolled back
with it. That is D4.

> "A transaction is a group of statements the database treats as one. For us the booking and the credit
> it spends are one transaction, so we can never charge a company for a booking that did not happen."

## ACID

Atomicity, consistency, isolation, durability.

> "Atomicity is all or nothing. Consistency is that the constraints still hold when it is over. Isolation
> is that another transaction running at the same time does not see our half-finished work. Durability is
> that once it says committed, a crash cannot take it back."

## Deadlock

Her example: Ploy sends Mark money and Mark sends Ploy money in the same second. Each transfer is two
UPDATEs. Ploy's transaction locks row 1 and wants row 2, Mark's locks row 2 and wants row 1, and neither
can finish. After about a second Postgres sees the cycle, cancels one with an error, that one rolls back,
and the application retries it. The lab's own fix was to lock the rows in a fixed order, ascending by
customer id, so no cycle can form.

In DeskNest: every insert into `credit_transaction` makes the trigger run
`UPDATE company SET credit_balance = ...`, which locks one `company` row until the transaction ends. Two
bookings by the same company queue on that row, and that waiting is what makes the balance correct. That
part is not a deadlock, because both transactions wait on the same single row and a cycle needs two.

But we do have one, and we found it by measuring rather than reasoning. It is on the booking side:
Postgres writes a new booking's index entry before it runs the exclusion check, so two sessions inserting
overlapping bookings into the same room can each end up waiting on the other inside that window. D4's
test 5 measured 29 deadlocks in 5,311 attempts, and an earlier run 25 in 5,427, so about one in
200 rather than a fixed number.

> "Yes, and we have one. Two people booking the same room at the same instant can deadlock inside the
> exclusion check, because Postgres writes the index entry before it checks it. Postgres kills one of them,
> the room still ends with one booking, and our app has to retry on error 40P01."

**If she asks what you would change:** *"Nothing in the schema. It is the client that has to retry, and a
feature that books several rooms at once should insert them in space_id order, the way the session 5 lab
locked rows in customer id order."*

## Index

An index is a second structure the database keeps beside the table so it can find rows without reading
all of them, paid for with disk and with slower writes.

DeskNest keeps two, both measured in `D3_data_queries/explain.out.txt`:

```sql
CREATE INDEX booking_space_time_confirmed
  ON booking (space_id, starts_at) INCLUDE (ends_at) WHERE status = 'confirmed';
CREATE INDEX credit_tx_spend_time
  ON credit_transaction (created_at) WHERE kind IN ('booking', 'refund');
```

> "Partial, because every row the query wants has status confirmed, so there is no reason to index the
> cancelled ones. Covering, because the query needs only ends_at from the row, so with INCLUDE it never
> opens the table at all: the plan says Index Only Scan, Heap Fetches 0, and the pages it touches fall
> from 2,929 to 108."

The one we measured and did not keep is the interesting answer: an index on
`access_event (member_id, location_id, occurred_at)` costs 5,392 kB on a 10 MB table, and on the whole
period the planner refuses to use it (48.7 ms without, 53.9 ms with). It pays only on a query scoped to
one location and one week. D1 section 5 projects that table at 4.4 M rows a year, and that is when to
measure it again.

## How you create an index, and when

`CREATE INDEX name ON table (columns);`, plus `WHERE` for a partial one and `INCLUDE` for a covering one.
`CREATE INDEX CONCURRENTLY` on a live table, because the plain form locks out writes.

> "We did not add one until EXPLAIN ANALYZE showed us the plan without it. Three of the eight questions
> needed nothing: Q1 already runs on the GiST index the EXCLUDE constraint creates to stop double
> bookings, so one constraint pays for both the rule and the search."

## RPO and RTO (the S12 slide)

RPO is how much data we can afford to lose, measured in time. RTO is how long we can be down.
`pg_dump` gives an RPO of "since the last dump". Point-in-time recovery, a base copy plus every WAL
record, gives seconds. Managed services include daily backups and usually charge extra for PITR.

> "We want RPO one minute and RTO four hours. One minute because company.credit_balance has to equal the
> sum of its ledger, so restoring to a point where a debit survived and its booking did not would break
> the invariant our checks.sql tests. Four hours because the locations are open 08:00 to 20:00, so longer
> than that loses a third of a trading day. A nightly dump would not meet it, so this needs WAL archiving,
> which on a managed plan is the paid tier."

## If she asks why there are triggers when the course never showed one

> "Session 5 said if the database can check a rule, the database checks it and the application does not,
> and the example was a balance that must never go below zero while two withdrawals arrive at once. That
> is our credit rule. A CHECK cannot see two tables, so the balance is kept by a trigger in the same
> transaction as the ledger row."
