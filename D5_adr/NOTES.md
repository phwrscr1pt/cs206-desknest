# D5 notes: raw material, not the ADR itself

Collected as it came up. The ADR itself follows the brief's section 6 template
(Context / Options considered / Decision / Consequences).

## The one line the lecturer asked for (S12 slide, 2026-12-15)

> "For your project: one line in the ADR with your RPO and RTO, and how you would meet them."

RPO is how much data we can afford to lose, measured in time. RTO is how long we can be down.
The slide's three options: `pg_dump` (RPO = since the last dump), point-in-time recovery, which is a base
copy plus every WAL record (RPO = seconds), and a managed service, where daily backups are included and
PITR is often a paid add-on.

What our own numbers say, from D1:

- `credit_transaction` is an append-only ledger and `company.credit_balance` must equal its sum, which
  `D3_data_queries/checks.sql` checks. Restoring to a point where a debit survived and its booking did
  not, or the other way round, breaks that invariant. So the recovery point has to be a single instant
  across all tables, which is what PITR gives and a nightly dump does not.
- D1 §5: writes peak under 10 a second, so one minute of loss is at most a few hundred rows, and
  D1 §5 puts bookings, credits and payments under a 7-year accounting retention.
- Opening hours are 08:00-20:00, so four hours down is a third of a trading day at every location.

Draft line: **RPO 1 minute, RTO 4 hours, met by a daily base backup plus WAL archiving (PITR).**
The honest consequence: our managed plan includes daily backups only, which is an RPO of up to 24 hours.
PITR is the paid tier. Check what the plan includes before claiming the number.

## Deadlock (session 5), and where it sits in this schema

Her example: Ploy sends Mark money and Mark sends Ploy money in the same second. Each transfer is two
UPDATEs. Ploy's transaction locks row 1 and wants row 2; Mark's locks row 2 and wants row 1. Neither can
finish. After about a second Postgres sees the cycle, cancels one transaction with an error, that one
rolls back, and the application retries it. The S5 lab's own fix is to touch the rows in a fixed order,
ascending by customer id, so a cycle cannot form.

In DeskNest, every `INSERT INTO credit_transaction` fires `credit_tx_apply`, which does
`UPDATE company SET credit_balance = ...`. That takes a row lock on one `company` row and holds it to the
end of the transaction. Two bookings by the same company therefore queue, which is what we want and what
D4 has to show. It is not a deadlock: both transactions wait on the same single row, so there is no cycle.

No operation in this schema locks two `company` rows, so the wallet deadlock has no shape to take on the
`company` table. It would appear there the day we let one company transfer credits to another, and the fix
would be the lab's: order the two companies by `company_id` and lock them in that order.

Corrected after measuring (D4 tests 4 and 5): a deadlock does happen here, on the booking side rather than
the credit side. Postgres writes a booking's index entry before it runs the exclusion check, so two sessions
inserting overlapping bookings into one room can each end up waiting on the other inside that window. Test 5
measured 29 of them in 5,311 attempts, and an earlier run 25 in 5,427. The consequence for the application is a retry on SQLSTATE 40P01.

## Still to decide for the ADR

- `access_event`: 174,150 rows in 91 days here, and D1 §5 projects 4.4 M a year. The index measured for
  Q4 cost 5,392 kB and the planner refused it on the whole-period report (`D3_data_queries/indexes.sql`).
  This is the non-relational-or-not decision the brief requires.
- `usd_rate` on `payment` against the separate `exchange_rate` table.
- The composite foreign key on `access_event (space_id, location_id)`.
- `team_plan` and whether a quantity belongs on it.
- The second UNIQUE on `space`, which exists only as the target of that composite FK.
- Q7: location-wide amenities have no usage signal, so they cannot be ranked (D1 assumption 5).
