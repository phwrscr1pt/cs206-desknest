> **The long version, frozen at commit `1b8e65a` (16 Dec).** The two-page record handed in is `D5-adr.md`; this file keeps the full reasoning and every number behind it, for the defence. It is not kept in step with later edits.

# DeskNest: D5 Architecture Decision Records

**Status:** draft for Checkpoint 2 (S12, Tue 15 Dec): Claude's draft as the base, six additions from Fay's own ADR, then
the fixes from the S12 workshop's AI objections (`D5_adr/S12-workshop.md`, step 4). Not reviewed by another team.
**Numbers:** D1 §5 estimates, and measurements on the D3 seed (PostgreSQL 17.12, 46,553 bookings over 91 days).
**Terms:** RPO is how much data we can lose, measured in time. RTO is how long we can be down. WAL is Postgres's log of
every change. PITR (point-in-time recovery) is a base copy plus that log, replayed to any chosen second.

---

# ADR-1: Keep everything in PostgreSQL: bookings, credits, door and Wi-Fi events, and the reports

## Context

DeskNest has two kinds of work. **Q1 (free meeting rooms) and Q2 (credit balance) must be exact, in real time**,
and the critical write (D4), no space double-booked and no company's credits below zero, must hold for two requests
arriving at the same moment. **Q3 utilisation, Q5 revenue and Q7 amenities may be up to 24 h old** (D1 §5). Q4
(no-shows) is a weekly report for location managers (D1 §2), so we treat it the same way. The largest table is the door and Wi-Fi log, and D1 left one question open for here: Postgres
or an analytics store?

| Number | Value | Assumption / source |
|---|---|---|
| Rows per day, main event table | bookings **~1,500 / day** (busy-day ceiling); door and Wi-Fi events **~12,000 / day**, the largest table | D1 §5. The seed runs lower: 512 bookings and 1,914 events a day |
| Peak writes per second | **under 10 / s**, designed for 10 / s | bookings and door events around 09:00 (D1 §5) |
| Peak reads per second, hottest query (Q1) | **~0.5 / s** at 08:30–09:30, designed for **10 / s** | ~5 searches per booking (D1 §5). Q1 measured at **1.473 ms** on a warm cache (D3-performance.md) |
| Size after one year | **2.2 GB** by the workshop rule (5.5 M rows × 200 B × 2); **0.55 GB** using measured row sizes; D1 estimated 0.6–1.1 GB | measured with indexes by `D5_adr/table-sizes.sql`, recorded in `table-sizes.out.txt`: access_event 83 B per row, booking 206, credit_transaction 144, payment 117 |
| How fresh the reports must be | Q1, Q2 exact. Reports up to 24 h. Exchange rates daily | D1 §5 |
| Database down for 10 minutes | nobody can book or see their credits; doors still open | *assumption, to confirm:* door and Wi-Fi controllers buffer their events and send them again |
| RPO / RTO | **RPO 1 minute, RTO 4 hours** (the target; today's plan gives up to 24 h, see Consequences) | one RPO for every table, because a restore must land on one instant (see Decision); 4 hours is a third of a 12-hour trading day (Fay's ADR, `NOTES.md`) |

With retention (events 2 years; bookings, credits and payments 7 years, D1 §5) the database levels off at about 16.6 M rows: **6.6 GB** by
the workshop rule, **2.1 GB** by measured row sizes. For scale, one PostgreSQL server takes "thousands of writes per
second" and "hundreds of GB" (S10 lab sheet).

One boundary arrives well before any of those. `shared_buffers` on the test server is **128 MB**, which is
16384 × 8 kB = 134,217,728 B, and at the measured 83 B a row that is **1.62 M** `access_event` rows, or 135 days
of D1's 12,000 events a day. That is an upper bound and not a date: the pool is shared, and on day zero 27 MB of
the 41 MB database is already the other tables (`table-sizes.out.txt`), so in practice the table stops fitting
sooner. Every Q4 measurement in D3 was taken while the whole 14 MB table sat in cache, which is why D3 could not
tell whether the index it refused was worth keeping: the pages it would have saved were free to read anyway.
Re-measuring is worth doing when the table stops fitting, which is why the trigger below is a size and not an
age.

## Options considered

1. **PostgreSQL alone.** Bookings, ledger, payments, events and reports in one database.
   - *Pros:* the critical write is one transaction. The EXCLUDE constraint and `CHECK (credit_balance >= 0)` live in the
     same database, so a booking and its credit debit commit or fail together. Q1 needs no index of its own: the
     GiST index the EXCLUDE constraint already builds answers it in 0.158 ms, and measuring that showed the covering
     index we added for Q3 makes Q1 slower, 1.473 ms, because it cannot test a time range (D3-performance.md). One
     system to back up and monitor.
   - *Cons:* reports and bookings share one server, so a heavy report can slow Q1 in the 09:00 peak. A row store reads
     whole rows to count them. Q4 over 91 days takes 63.3 ms on 174,150 events; a year of events at D1's rate is 25×
     that, roughly **1.6 s** (*inference: assumes time grows with rows, not measured*). Keeping events for only 2 years
     means deleting ~12,000 rows a day.

2. **PostgreSQL + Redis for room availability.** Keep a free/booked map per room in Redis and answer Q1 from it.
   - *Pros:* sub-millisecond reads; search traffic leaves the database.
   - *Cons:* Q1 must be exact, and a cache can say "free" when the EXCLUDE constraint says taken. Every booking still
     has to go through Postgres, so the cache saves a read but not the rule. Two writes per booking that can disagree.
     At the design load Q1 costs 10 × 1.473 ms ≈ **15 ms of database time per second** (*inference from one warm-cache
     query, not a load test: about 1.5% of one core*): there is little load to take away.

3. **PostgreSQL + DuckDB (columnar) for events and the weekly reports.** Copy events and bookings to DuckDB every
   night; run Q3, Q4 and Q7 there.
   - *Pros:* column storage and compression suit "count events per member per week"; reports never touch the booking
     server.
   - *Cons:* a second system and a copy job to build, test and operate. Q4 joins bookings to events, so bookings have
     to be copied too, which makes two copies of the truth. A nightly copy that fails gives a report that is stale
     without saying so. At 4.4 M events a year (about 0.37 GB measured) it solves a problem we do not have yet.
     Note that freshness is not an argument against this option: D1 §5 allows these reports to be 24 h old, so a
     nightly copy would serve them. What rules it out is the copy of `booking` it needs, which makes two copies of
     the truth for a table the critical write depends on.

## Decision

**Option 1: PostgreSQL alone.** Our numbers are two orders of magnitude below what one server handles (10 writes/s
against "thousands", 2.2 GB a year against "hundreds of GB"), Q1 must be exact, and the reports may be 24 h old. Both
other options keep the booking and its debit in Postgres; what they add is a second copy of data to keep in step with
it, for a load we have not seen.

Backups favour it too. `company.credit_balance` must equal the sum of its ledger, and `D3_data_queries/checks.sql`
tests that, so a restore has to land on one instant across every table, or a debit survives whose booking does not.
One database does that in one PITR restore. With a second store, its copy has to be rebuilt from Postgres after every
restore: one more step inside the 4-hour RTO.

## Consequences

- **Easier:** D4 is one transaction in one database; one backup; every question is SQL over the same tables; Q1 reuses
  the constraint's index.
- **Downside we accept:** reports compete with bookings on one server. We run them outside 08:30–09:30 local time.
  If that is not enough, the next step is a **read replica** for reports (24 h freshness leaves room for replica lag),
  before any new kind of store.
- **Downside we accept:** one server is one point of failure. 10 minutes down means 10 minutes without bookings.
- **Operate and monitor:** RPO 1 minute and RTO 4 hours need PITR, a daily base backup plus continuous WAL archiving
  (what our plan gives today is the next point). Once a month, restore to a test database, time it against the 4 hours,
  and run `checks.sql`: its invariants must read 0 after a restore. Watch Q1's mean and maximum time
  (`pg_stat_statements`, which keeps no percentiles) and its p95 at 09:00 from the application's request log, the
  size of `access_event` against the 1.62 M rows that fill the cache, how long the nightly reports take, and free
  disk. Also watch that WAL archiving is actually running: the S12 slide's rule is that a backup nobody has restored
  from is a hope and not a backup. **Who fixes it** (decided 15 Dec): Leo owns the backups and the monthly restore test, Fay the monitoring above.
  Whoever sees a problem first fixes it, and the other confirms with `checks.sql`.
- **Downside we accept, and the gap in the RPO above:** our managed plan includes daily backups only, so today's real
  RPO is up to **24 hours**, not 1 minute. The S12 slide says PITR on Supabase and RDS is often a paid add-on and to
  check what the plan includes; we checked, and it is. **Decided (15 Dec): we buy PITR before DeskNest takes
  real bookings, and accept the 24 hours while it is a course project.** A lost day is up to ~1,500 bookings, ~1,100
  credit movements and ~400 payments (D1 §5), and money rows cannot be rebuilt from anywhere else. Setting up WAL
  archiving ourselves was the third option; it would undo the reason we chose a managed service.
- **Retention:** delete events older than 2 years every night. If that delete gets slow, partition `access_event` by
  month and drop whole months instead.
- **Revisit when:**
  - Q1's p95 passes **50 ms** in the 09:00 peak: check whether a report was running, then move reports to a read
    replica first;
  - `pg_total_relation_size('access_event')` passes **100 MB**, which is where it starts competing with the rest
    of the database for the 128 MB pool, rather than the 4.4 M rows a year of D1's rate would take: re-measure Q4
    and add the `(member_id, location_id, occurred_at)` index that D3 measured and refused (D3-performance.md);
  - `access_event` passes **50 M rows**, or a weekly report takes over **10 s**: partition by month, then reconsider
    option 3;
  - writes pass **1,000 / s** (100× the design figure), or management wants door analytics fresher than 24 h.

---

# ADR-2 (optional): Amenities and room equipment in link tables, not a JSONB column

## Context

The case's twist: each location offers different amenities and each room has different equipment. Q7 ranks room
equipment by booked hours. Location-wide amenities such as the shower or the café have no usage signal, so they are
listed, not ranked (D1, assumption 5). The seed has **9 amenities** (shower, lockers, cafe, bike
parking, phone booth, whiteboard, projector, video kit, conference phone), **10** location-amenity rows and **168**
room-equipment rows across 510 spaces.

## Options considered

1. **Link tables** (D2 as built): `amenity`, `location_amenity`, `space_amenity` with `quantity > 0`.
   - *Pros:* a room points at a catalog row by id, so its equipment is never free text, and the foreign key stops it
     pointing at an amenity the catalog lacks. Q7 is a join and a GROUP BY. Whether something is location-wide or room equipment is decided by which table holds the row
     (D2-normal-form.md).
   - *Cons:* an attribute only some equipment has (a screen's size, a video kit's model) needs a new column or table.
     And `amenity.name UNIQUE` is case-sensitive: `'projector'` and `'Projector'` both insert (tested on PostgreSQL 17).
2. **A JSONB column**: `location.amenities` and `space.equipment`, e.g. `{"projector": 1, "whiteboard": 2}`.
   - *Pros:* any location or room can list anything without a schema change; a GIN index answers "rooms with a
     projector" with `@>`.
   - *Cons:* no foreign key and no CHECK on the values, so a typo becomes a new amenity and Q7 counts it apart. Q7 has
     to unpack every row with `jsonb_each`. With a fixed list of 9, the flexibility buys nothing yet.

## Decision

**Option 1: link tables.** 9 amenities and the 168 rows linking them to rooms form a small, fixed list. Q7 is only right if each
room's equipment refers to one catalog entry, which the link table and its foreign key guarantee.

## Consequences

- **Easier:** a new amenity is an INSERT, not a migration; Q7 is plain SQL.
- **Done 16 Dec:** `CREATE UNIQUE INDEX amenity_name_ci ON amenity (lower(name));` so the catalog cannot hold two
  spellings of one amenity (`D2-schema.sql` line 59, test 30).
- **Downside:** per-item attributes need a schema change.
- **Revisit when:** equipment needs attributes that differ by kind (screen size, kit model). Then add a
  `details jsonb` column to `space_amenity` and keep the link table and its foreign key. Also revisit if locations
  start defining their own amenities and the list grows past about 50.
- **Measured since this was drafted:** `queries.sql` exists, and Q7 runs in about **9 ms** on the seed
  (`D5_adr/q7-timing.sql`, recorded in `q7-timing.out.txt`). The link tables also let Q7 check itself: counting the four
  room amenities from the seed's capacity rule, without reading `space_amenity` at all, gives 60, 48, 36 and 24,
  which add to the **168** rows in `space_amenity` exactly. A JSONB column could not be checked that way, because
  the check and the answer would both read the same unvalidated strings.
