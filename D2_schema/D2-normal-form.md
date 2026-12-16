# DeskNest — D2 note on normal form

**The schema is in 3NF except one tolerated transitive dependency (a location's currency). The credit balance is
derived data we store on purpose, which is redundancy, not a 3NF violation (see below).** Every table has a primary key; every column holds one value (1NF);
in the three tables with a composite key no column depends on part of it (2NF); and no non-key column
depends on another non-key column (3NF), except where stated below.

## Table by table
| Table | Key | Every other column depends on | Note |
|---|---|---|---|
| currency | currency_code | the code | |
| location | location_id | the location | `currency_code` also follows from `country_code`: see below |
| space | space_id | the space | prices are set per space, not per type |
| amenity | amenity_id | the amenity | |
| location_amenity | (location_id, amenity_id) | — (no other column) | the twist |
| space_amenity | (space_id, amenity_id) | the whole pair (`quantity`) | the twist |
| company | company_id | the company | `credit_balance`: deliberate, see below |
| team_plan | plan_id | the plan | |
| member | member_id | the member | |
| booking | booking_id | the booking | no price and no payer here: they live in the ledger and in payment |
| credit_transaction | credit_tx_id | the movement | append-only |
| access_event | access_event_id | the event | `location_id` also follows from `space_id` when a room is named: see below |
| payment | payment_id | the payment | a booking payment has no location of its own (it comes from the space) |
| exchange_rate | (currency_code, rate_date) | the whole pair (`usd_per_unit`) | |

## Deliberate denormalisation
**`company.credit_balance` = SUM(`credit_transaction.delta`).** It is a derived running total. It does not break
3NF: it depends only on the key (`company_id → credit_balance`), so this is redundancy across two tables, not a
dependency between non-key columns. (Until 16 Dec this note and slide 5 called it "the one exception" to 3NF; a
correctness review of our study page showed that was wrong.) We keep it on purpose for two reasons:
1. The rule "credits never go negative" needs **one row to put a CHECK on and to lock**. Two concurrent
   bookings by the same company queue on that row, and the second one sees the first one's debit (D4).
2. Q2 and Q6 read the balance without summing the ledger.

**How it stays correct:** a trigger (`credit_tx_apply`) updates the balance **inside the same transaction**
as every new ledger row, so if the CHECK fails, the ledger row is rolled back with it. The ledger is
append-only (UPDATE and DELETE are rejected), so no other event can change the sum. This is what
session 5 asked for: if the database can check a rule, the database checks it and the application does
not. That session's own worked example was a balance that must never go below zero while two
withdrawals arrive at once, which is this rule exactly. The textbook keeps a derived total the same
way (`Total_sal` maintained by triggers, Elmasri & Navathe §26.1.1). Reconciliation, any time:
`SELECT … WHERE credit_balance <> (SELECT SUM(delta) …)` returns no rows (tested).
**What the schema does not stop:** a direct `UPDATE company SET credit_balance = …`, or a company created with a nonzero
balance, changes the balance without a ledger row (tested: balance 500, ledger 0; the CHECK still keeps it from going
negative). We chose not to add a guard trigger: the application role will not be granted UPDATE on `credit_balance`
or INSERT of a nonzero balance, and the reconciliation query above detects any drift.

## Redundancy we tolerate
- **`access_event.location_id` when `space_id` is set.** Building-door and Wi-Fi events have no room, so the
  column is needed anyway. A composite foreign key `(space_id, location_id) → space(space_id, location_id)`
  makes it impossible to log a room at the wrong location (tested), so the redundancy can't disagree.
- **`location.currency_code` follows from `country_code`** (a transitive dependency, under our rule that each country
  has one billing currency: `country_code` is not a key, so this is the schema's one real departure from 3NF). With three locations
  that never change, a separate country table would add a join to every revenue query and remove no real
  risk. `currency_code` is still a foreign key to `currency`, so it can't be a typo.

## What we removed to reach this (from our first draft)
| Was | Why it went |
|---|---|
| `booking.credits_charged`, `booking.amount_local`, `booking.company_id` | the same facts as the ledger debit and the card payment: two places to disagree |
| `booking.status` values `completed`, `no_show` | derived from the time and from door events; Q4 computes them |
| `payment.currency_code`, `payment.member_id`, a location on booking payments | follow from the location, from the booking, from the space |
| `amenity.kind` | an amenity can be both location-wide and in a room (a whiteboard); the link table says which |
| `company.low_credit_threshold` | Q6 uses days of spend left instead of a fixed number |

## Rules enforced by triggers (16 Dec)
- A booking lies inside its location's opening hours (starts at or after opening, ends at or before closing, on one
  local day) and is on an active space: trigger `booking_fits_its_space`. New hours or a new time zone that would leave
  a booking outside are refused: trigger `location_hours_keep_bookings`. Tested in `work/d2-rule-tests.sql` 24–29.
  Until 16 Dec this line was in the list below, with D4 named as the guard, but neither D4 nor `book_space()` checked
  the hours: a 03:00 booking was accepted.
- Not covered: moving a space to another location is not re-checked against its bookings (only the owner can change
  `location_id`).
- Cancelling a confirmed booking refunds its credit debit in full, in the same statement: trigger
  `booking_cancel_refund` (rule tests 31–33, access test B17). The seed's refunds and Q6 already assumed this.

## Rules the schema does not enforce (the booking transaction does, D4)
- The company that pays is the member's company; individual members pay by card, not credits.
- A booking is paid exactly once: by credits or by card.
