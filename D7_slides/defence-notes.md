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
> is how much of each other's work transactions running at the same time can see: Postgres's default,
> read committed, never shows uncommitted work, and serializable makes the result the same as running them
> one at a time. Durability is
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

## Who can see what: roles and row-level security

She asked this twice on Friday of session 11. Two separate things do the work.

A **GRANT** decides which tables and which columns a role may touch. A **policy** decides which rows. A
manager is granted `member(member_id, company_id, full_name, home_location_id)` but not `email`, and a policy
then keeps only the members who booked at that manager's location.

DeskNest has five roles, one per job in D1 §2: `desknest_member`, `desknest_company_admin`,
`desknest_manager`, `desknest_finance`, `desknest_door`. They are `NOLOGIN`, so nobody logs in as a role; the
application has its own login and is granted the role of the screen it serves. Row-level security is on for 10
tables, with 24 policies, and `work/access-tests.sql` proves it with 45 tests, each rolled back.

Who the request is for is a setting the server writes after login, for one transaction only:
`SET LOCAL app.member_id = '2958'`. With no setting the value reads as NULL, and NULL matches nothing, so the
role sees no rows. That is what default-deny means: with security on and no policy
that fits, the role is shown nothing.

The application never logs in as the owner, because the owner skips row-level security entirely.

## SQL injection

*"Never build SQL from user text."* Values go in as parameters, never glued into the string. DeskNest has no
application yet, so this is a rule for whoever writes one. Booking goes through `book_space()`, which takes
parameters, so the booking screen has nothing left to glue. The roles are what limits the damage if someone writes it the wrong way anyway. A member's login
cannot read another company's rows even if a query asks for all of them, because the policy filters first.

## How a schema change ships to a live DeskNest

Session 12: expand, then contract. Four deploys, never one.

1. Add the new column or table. Nothing reads it yet, so nothing breaks.
2. Write to both the old and the new place.
3. Backfill the rows that existed before step 1.
4. Stop reading the old place, then drop it.

Every step is its own file in git, numbered, and an old file is never edited. `work/ai-pair-s12/` holds the
one we wrote for session 12, a trigger that refuses a booking outside the location's opening hours. The first
attempt had three faults, all found by running it on the seed: it never looked at the rows that already
existed, it watched only `booking`, so one UPDATE on `location` broke 6,084 rows in silence, and it did the
whole scan inside one deploy. The fixed version is the expand step on its own, with the backfill and the check
on the other two tables split out.

## RPO and RTO (the S12 slide)

RPO is how much data we can afford to lose, measured in time. RTO is how long we can be down.
`pg_dump` gives an RPO of "since the last dump". Point-in-time recovery, a base copy plus every WAL
record, gives seconds. Managed services include daily backups and usually charge extra for PITR.

> "We want RPO one minute and RTO four hours. One minute is a business choice: we will not lose more
> than the last minute of bookings and credit movements. The balance and its ledger come back consistent
> at any restore point anyway, because a booking and its debit are one transaction. Four hours because
> nobody is at risk while a desk booking waits, and four hours is at most a third of a 12-hour trading day. A nightly dump would not meet it, so this needs WAL archiving,
> which on a managed plan is the paid tier."

## If she asks why there are triggers when the course never showed one

> "Session 5 said if the database can check a rule, the database checks it and the application does not,
> and the example was a balance that must never go below zero while two withdrawals arrive at once. That
> is our credit rule. A CHECK cannot see two tables, so the balance is kept by a trigger in the same
> transaction as the ledger row."

## The five about the work done after 15 December

These cover D3 and the measurements. The talking guide walks D1 to D5, but it was written before
this work existed, so these are the ones neither of us can answer from it. The individual question
goes to either of us about any part, so both of us learn all five.

### Why the data is the same every time it is built

> "There is no `random()` in `seed.sql` and no `now()` in any query. Rows come from the md5 of a key,
> and the file sets its time zone at the top. We re-ran the whole build and `checks.out.txt` and
> `queries.out.txt` came back identical byte for byte, so a recorded answer can be checked against a
> fresh database."

The build takes 3.3 seconds from an empty database: 0.0 for the schema, 3.2 for the seed, 0.1 for the
indexes, three runs recorded in `build-timing.out.txt`. That is why we can rebuild it in front of you.
(Measured on 15 Dec with Homebrew PostgreSQL, before the opening-hours trigger. On 16 Dec in Docker the
trigger made no difference we could measure: the seed averaged 12.9 s with it and 13.3 s without, over
three alternating runs that each varied by about 3 s. Docker on that Mac is slower overall, so re-time
on the machine you demo from.)

### What `checks.sql` is for

> "Seven invariants that must all come back zero: a balance that disagrees with its ledger, a company
> below zero credits, a booking outside opening hours, two confirmed bookings that overlap, a booking
> on an inactive space, a payment with no exchange rate on or before its day, and an access event at
> the wrong location for its space."

Five of the seven also have a constraint or trigger behind them: the overlap is the EXCLUDE, the
balance and the negative credits are the CHECK and its trigger, the wrong location is the composite
foreign key, and opening hours are the trigger added on 16 Dec. That does not make them unbreakable, so
`checks.sql` still runs them: a company created with an opening balance breaks the first line, and the
opening-hours line can break through the gaps named below. The payment-rate line is only
a check. The inactive-space line is half and half: the same trigger refuses a new booking on a retired
space, but retiring a space that already has bookings is allowed, so that line can read non-zero, and
then it is the list of bookings someone has to cancel.

Tell how we got there, because the gap was real. **Until 16 Dec a booking at three in the morning was
accepted**, although every location opens at 08:00 and closes at 20:00: we tried it and it inserted.
The seed never produces one, so the zero only proved that our data obeyed the rule. Opening hours need
the location's row, which a CHECK cannot see, so we moved the trigger from the S12 AI pair block into
D2 — and testing it found that it let **19:00 → 07:00 the next day** through: both times are inside
08:00–20:00, only the dates differ. The fix is one more condition, start and end on the same local day,
and `checks.sql` had the same blind spot, so it got the same line. `work/d2-rule-tests.sql` 24–29 test
it: 03:00 and overnight rejected, the 08:00 and 20:00 edges accepted, a retired room rejected, new
hours that would strand a booking rejected, cancelling still allowed.

If she asks where a member's credits go when they cancel:

> "Back to the company, in full, in the same statement. A trigger reverses the booking's debit as a refund
> row, and the ledger trigger puts the balance back. Our seed already wrote those refunds and Q6 counts
> them; until 16 Dec nothing in the database wrote one when a member really cancelled."

Why `SECURITY DEFINER`: a member may not write the ledger, so as an ordinary trigger the cancel fails with
"permission denied for table credit_transaction" (we tried it). As definer it writes exactly one row, the
booking's own debit reversed, at most once per booking. A booking paid by card has no debit, so nothing is
written; the card refund is the payment provider's job.

If she asks what the triggers still do not cover: moving a space to another location is not re-checked
(only the owner can change `location_id`), and a location has one pair of hours, so it cannot shorten
them while any booking, past ones included, would fall outside. And they do not lock: the triggers only
read the other table, so a booking and a change of opening hours made at the same moment, neither yet
committed, can each miss the other under read committed, and both commit. The fix is to lock the space
and location rows with `FOR SHARE` before checking and keep the lock to the end of the transaction; it is
not written or tested yet.

### Why Q3's index barely changes the clock and we kept it anyway

> "Pages fall from 2,929 to 108 and the time only goes from 3.801 to 3.309 milliseconds. The table is
> 10 megabytes and the cache is 128: every buffer in both plans is a shared hit, so the pages it saves
> cost CPU, not disk reads. We kept it for the pages, because that is the number that still means
> something when the table outgrows memory."

If she pushes: the same reasoning is why we did not keep the Q4 index. There the index was 5,392 kB
on a 10 MB table and the planner refused it over the whole period, so we paid pages for nothing.

### Why the planner picks the slower index for Q1

> "It compares two cost estimates, 5.48 against 8.30, and takes the cheaper. The cheaper one is the
> covering index, which estimates 84 rows and actually reads 225. The GiST estimates one row and reads
> one. The estimate that is exactly right is the one it rejects."

And the condition: it only makes that choice after `ANALYZE`. On a database seeded but never analyzed
it picks the GiST and is accidentally right. Autovacuum analyzes the table on its own, so the slower
choice is what production settles on. Measured: 1.309 to 1.358 ms with the covering index, 0.175 to
0.180 ms without it, same session, same cache.

### The derived balance, which is not a 3NF exception, and how we catch it drifting

> "`company.credit_balance` is stored although the ledger could compute it. It is not a 3NF violation:
> it depends only on company_id, the key; it is redundancy we keep on purpose. Our one real departure
> from 3NF is location.currency_code, which follows from country_code. We keep the balance because a
> CHECK can only see one row and the rule is that it never goes below zero. A trigger writes it in the same
> transaction as the ledger row, and one query sums the ledger against the stored balance for all 300
> companies. It returns nothing."

The honest part: the schema does not force a company to start at zero. Insert one with a balance and
no ledger rows and the reconciliation query never comes back empty again. A `BEFORE INSERT` trigger
forcing zero would close it, and it is not written yet.

### If she asks which of us wrote what

> "We split the writing and then read each other's. The marks are for the team's work, so we each
> answer for all of it."

Do not name who wrote which file unless she asks directly. If she does, answer plainly and then say
what you checked in the other's part, because that is the part she is testing.
