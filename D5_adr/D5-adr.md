# DeskNest: D5 Architecture Decision Records

Leo and Fay · Numbers: D1 §5 and the D3 seed (PostgreSQL 17.12, 46,553 bookings, 91 days) · Full reasoning: `D5-adr-full.md`

# ADR-1: PostgreSQL alone, door and Wi-Fi events and reports included

## Context

Free rooms (Q1) and credit balances (Q2) must be exact in real time, and the critical write (D4) must hold for two
requests at once. Reports may be 24 hours old. The largest table is the door and Wi-Fi log: PostgreSQL alone, or an
analytics store beside it?

| Number | Value | Source |
|---|---|---|
| Rows per day | bookings ~1,500 (busy-day ceiling); door and Wi-Fi events ~12,000 | D1 §5 |
| Peak writes | under 10 per second | D1 §5 |
| Peak reads, hottest query | Q1 ~0.5 / s, designed for 10 / s; 1.473 ms a run | D1 §5, `D3-performance.md` |
| Size after one year | 2.2 GB by the workshop rule; 0.55 GB from the measured bytes per row at D1's yearly volumes (D1: 0.6–1.1 GB) | `table-sizes.out.txt`, D1 §5 |
| Freshness | Q1 and Q2 exact; reports up to 24 h | D1 §5 |
| Down for 10 minutes | nobody can book or see credits; doors keep working | assumption: door controllers buffer events |
| RPO / RTO | 1 minute / 4 hours | Decision |

## Options considered

1. **PostgreSQL alone.** *Pros:* a booking and its credit debit are one transaction, guarded by the EXCLUDE
   constraint and `CHECK (credit_balance >= 0)` in the same database. Q1 needs no index of its own. One system to
   back up and monitor. *Cons:* reports share the server with bookings and can slow
   Q1 at the 09:00 peak. A row store reads whole rows to count events: Q4 takes 63.3 ms over 91 days, about 1.6 s
   for a year (an estimate that assumes time grows with rows, not a measurement).
2. **PostgreSQL + Redis for room availability.** *Pros:* sub-millisecond reads; searches leave the database.
   *Cons:* Q1 must be exact, and a cache can say "free" when the constraint says taken. Every booking still goes
   through PostgreSQL, so two writes can disagree. At the design load Q1 uses about 15 ms of database time per
   second (10 × 1.473 ms, inferred, not load-tested): little load to move.
3. **PostgreSQL + DuckDB for events and reports, copied nightly.** *Pros:* column storage suits counting events;
   reports never touch the booking server. *Cons:* a second system and a copy job to run. Q4 joins bookings to
   events, so `booking` must be copied too: two copies of the table the critical write depends on. A failed copy
   gives a stale report that does not say so. Freshness is not the argument (a nightly copy meets 24 hours); the
   second copy of `booking` is.

## Decision

**PostgreSQL alone.** Our load is two orders of magnitude below one server's: under 10 writes a second against
"thousands", 0.55–2.2 GB a year against "hundreds of GB" (S10 lab sheet). Q1 must be exact; reports may be a day
old. Recovery stays simple: `credit_balance` must equal its ledger (`checks.sql`), so a restore must bring every
table back to the same instant, which one database does in one point-in-time restore.

**RPO 1 minute, RTO 4 hours, met by point-in-time recovery** (a daily base backup plus the WAL) and a restore test
timed every month. Four hours is acceptable for the business because nobody is at risk while a desk booking
waits, unlike a clinic appointment. The cost is at most a third of a 12-hour trading day's bookings, and members
who are already inside keep working.

## Consequences

What gets easier: D4 is one transaction, there is one backup, and every question is SQL over the same tables.

What we accept: reports compete with bookings, so they run outside 08:30–09:30, and a read replica comes before
any new store. One server is a single point of failure, and 10 minutes down is 10 minutes without bookings.

Our RPO has a gap today. The managed plan we are on backs up once a day, so we could lose up to 24 hours. A lost
day is up to ~1,500 bookings, ~1,100 credit movements and ~400 payments that nothing can rebuild. We decided on
15 Dec to buy point-in-time recovery before real bookings and to accept the 24 hours while this is a course
project.

To operate it: once a month, restore to a test database, time it against the 4 hours, and run `checks.sql`,
which must read 0. Watch WAL archiving, Q1's p95 at 09:00 (from the request log, since `pg_stat_statements`
keeps no percentiles), `access_event`'s size, nightly report times and free disk. Leo owns the backups and the
restore test, Fay the monitoring.

Events older than 2 years are deleted nightly. If that gets slow, partition by month and drop whole months.

We revisit the decision when:
    - Q1's p95 passes 50 ms at 09:00. Move reports to a replica first.
    - `access_event` passes 100 MB, where it starts competing for the 128 MB cache. Re-measure Q4 and the index D3 refused.
    - `access_event` passes 50 M rows, or a weekly report takes over 10 s. Partition by month, then reconsider option 3.
    - Writes pass 1,000 a second.

# ADR-2: Amenities and room equipment in link tables, not JSONB

**Context.** The twist: amenities differ by location and equipment by room. Q7 ranks room equipment by booked
hours. The seed has 9 amenities, 10 rows linking an amenity to a location and 168 linking one to a room.

**Options.** (1) *Link tables* `amenity`, `location_amenity`, `space_amenity`: a room points at a catalog row by id,
so equipment is never free text and Q7 is a join and a GROUP BY; a per-item attribute (screen size) needs a schema
change. (2) *A JSONB column* such as `{"projector": 1}`: anything can be listed without a migration, and a GIN index
finds "rooms with a projector"; but with no foreign key a typo becomes a new amenity that Q7 counts apart.

**Decision.** Link tables: nine amenities are a small, fixed list, and Q7 is only right if every room refers to the
same catalog entry. Q7 runs in about 9 ms (`q7-timing.out.txt`).

**Consequences.** A new amenity is an INSERT. A unique index on `lower(name)` (added 16 Dec) refuses
`'Projector'` once `'projector'` exists, which `UNIQUE (name)` alone did not. Revisit when equipment
needs attributes that differ by kind: add `details jsonb` to `space_amenity` and keep the foreign key.
