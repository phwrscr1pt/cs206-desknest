# DeskNest: D5 Architecture Decision Records

**Status:** draft for Checkpoint 2 (S12, Tue 15 Dec). Not yet reviewed by the team, another team or the lecturer.
**Numbers:** D1 §5 estimates, and measurements on the D3 seed (PostgreSQL 17.12, 46,553 bookings over 91 days).

---

# ADR-1: Keep everything in PostgreSQL: bookings, credits, door and Wi-Fi events, and the reports

## Context

DeskNest has two kinds of work. **Q1 (free meeting rooms) and Q2 (credit balance) must be exact, in real time**,
and the critical write (D4), never double-book a room and never let a company's credits go negative, must hold for two
requests arriving at the same moment. **The reports (Q3 utilisation, Q4 no-shows, Q5 revenue, Q7 amenities) may be up
to 24 h old** (D1 §5). The largest table is the door and Wi-Fi log, and D1 left one question open for here: Postgres
or an analytics store?

| Number | Value | Assumption / source |
|---|---|---|
| Rows per day, main event table | bookings **~1,500 / day** (busy-day ceiling); door and Wi-Fi events **~12,000 / day**, the largest table | D1 §5. The seed runs lower: 512 bookings and 1,914 events a day |
| Peak writes per second | **under 10 / s**, designed for 10 / s | bookings and door events around 09:00 (D1 §5) |
| Peak reads per second, hottest query (Q1) | **~0.5 / s** at 08:30–09:30, designed for **10 / s** | ~5 searches per booking (D1 §5). Q1 measured at **1.359 ms** (D3-performance.md) |
| Size after one year | **2.2 GB** by the workshop rule (5.5 M rows × 200 B × 2); **0.55 GB** using measured row sizes | measured with indexes: access_event 83 B per row, booking 206, credit_transaction 145, payment 118 |
| How fresh the reports must be | Q1, Q2 exact. Reports up to 24 h. Exchange rates daily | D1 §5 |
| Database down for 10 minutes | nobody can book or see their credits; doors still open | *assumption, to confirm:* door and Wi-Fi controllers buffer their events and send them again |
| Data we can afford to lose (RPO) | bookings, credits, payments: **under 1 minute**. Door and Wi-Fi events: **15 minutes** | *our estimate, to confirm:* money rows cannot be rebuilt; events are sent again by the controllers |

With retention (events 2 years, money 7 years, D1 §5) the database levels off at about 16.6 M rows: **6.6 GB** by
the workshop rule, **2.1 GB** by measured row sizes. For scale, one PostgreSQL server takes "thousands of writes per
second" and "hundreds of GB" (S10 lab sheet).

## Options considered

1. **PostgreSQL alone.** Bookings, ledger, payments, events and reports in one database.
   - *Pros:* the critical write is one transaction. The EXCLUDE constraint and `CHECK (credit_balance >= 0)` live in the
     same database, so a booking and its credit debit commit or fail together. Q1 needs no index of its own: it probes
     the GiST index the EXCLUDE constraint already builds (1.359 ms). One system to back up and monitor.
   - *Cons:* reports and bookings share one server, so a heavy report can slow Q1 in the 09:00 peak. A row store reads
     whole rows to count them. Q4 over 91 days takes 48.7 ms on 174,150 events; a year of events at D1's rate is 25×
     that, roughly **1.2 s** (*inference: assumes time grows with rows, not measured*). Keeping events for only 2 years
     means deleting ~12,000 rows a day.

2. **PostgreSQL + Redis for room availability.** Keep a free/booked map per room in Redis and answer Q1 from it.
   - *Pros:* sub-millisecond reads; search traffic leaves the database.
   - *Cons:* Q1 must be exact, and a cache can say "free" when the EXCLUDE constraint says taken. Every booking still
     has to go through Postgres, so the cache saves a read but not the rule. Two writes per booking that can disagree.
     At the design load Q1 costs 10 × 1.359 ms ≈ **14 ms of database time per second** (*inference: about 1.4% of one
     core*): there is no load to take away.

3. **PostgreSQL + DuckDB (columnar) for events and the weekly reports.** Copy events and bookings to DuckDB every
   night; run Q3, Q4 and Q7 there.
   - *Pros:* column storage and compression suit "count events per member per week"; reports never touch the booking
     server.
   - *Cons:* a second system and a copy job to build, test and operate. Q4 joins bookings to events, so bookings have
     to be copied too, which makes two copies of the truth. A nightly copy that fails gives a report that is stale
     without saying so. At 4.4 M events a year (about 0.37 GB measured) it solves a problem we do not have yet.

## Decision

**Option 1: PostgreSQL alone.** Our numbers are two orders of magnitude below what one server handles (10 writes/s
against "thousands", 2.2 GB a year against "hundreds of GB"), the reports may be 24 h old, and the critical write needs
the booking and the credit debit in one transaction, which a second store would split.

## Consequences

- **Easier:** D4 is one transaction in one database; one backup; every question is SQL over the same tables; Q1 reuses
  the constraint's index.
- **Downside we accept:** reports compete with bookings on one server. We run them outside 08:30–09:30 local time.
  If that is not enough, the next step is a **read replica** for reports (24 h freshness leaves room for replica lag),
  before any new kind of store.
- **Downside we accept:** one server is one point of failure. 10 minutes down means 10 minutes without bookings.
- **Operate and monitor:** a nightly base backup plus continuous WAL archiving, so a point-in-time restore meets the
  1-minute RPO for money rows, and a test restore once a month. Watch Q1's p95 at 09:00 (`pg_stat_statements`), the
  size of `access_event`, how long the nightly reports take, and free disk. **Who fixes it:** *(team to name)*.
- **Retention:** delete events older than 2 years every night. If that delete gets slow, partition `access_event` by
  month and drop whole months instead.
- **Revisit when:**
  - Q1's p95 passes **50 ms** in the 09:00 peak: move reports to a read replica first;
  - `access_event` passes **4.4 M rows** (one year at D1's rate): re-measure Q4 and add the
    `(member_id, location_id, occurred_at)` index that D3 measured and refused (D3-performance.md);
  - `access_event` passes **50 M rows**, or a weekly report takes over **10 s**: partition by month, then reconsider
    option 3;
  - writes pass **1,000 / s** (100× the design figure), or management wants door analytics fresher than 24 h.

---

# ADR-2 (optional): Amenities and room equipment in link tables, not a JSONB column

## Context

The case's twist: each location offers different amenities and each room has different equipment. Q7 ranks amenities
by booked hours, so every amenity name must be counted once. The seed has **9 amenities** (shower, lockers, cafe, bike
parking, phone booth, whiteboard, projector, video kit, conference phone), **10** location-amenity rows and **168**
room-equipment rows across 510 spaces.

## Options considered

1. **Link tables** (D2 as built): `amenity`, `location_amenity`, `space_amenity` with `quantity > 0`.
   - *Pros:* foreign keys mean each amenity is spelled once, so "projector" and "Projector" cannot both exist. Q7 is a
     join and a GROUP BY. Whether something is location-wide or room equipment is decided by which table holds the row
     (D2-normal-form.md).
   - *Cons:* an attribute only some equipment has (a screen's size, a video kit's model) needs a new column or table.
2. **A JSONB column**: `location.amenities` and `space.equipment`, e.g. `{"projector": 1, "whiteboard": 2}`.
   - *Pros:* any location or room can list anything without a schema change; a GIN index answers "rooms with a
     projector" with `@>`.
   - *Cons:* no foreign key and no CHECK on the values, so a typo becomes a new amenity and Q7 counts it apart. Q7 has
     to unpack every row with `jsonb_each`. With a fixed list of 9, the flexibility buys nothing yet.

## Decision

**Option 1: link tables.** 9 amenities and 168 room rows form a small, fixed list. Q7 has to count them correctly,
and only a foreign key guarantees the names agree.

## Consequences

- **Easier:** a new amenity is an INSERT, not a migration; Q7 is plain SQL.
- **Downside:** per-item attributes need a schema change.
- **Revisit when:** equipment needs attributes that differ by kind (screen size, kit model). Then add a
  `details jsonb` column to `space_amenity` and keep the link table and its foreign key. Also revisit if locations
  start defining their own amenities and the list grows past about 50.
- **Still to measure:** Q7's time, once `queries.sql` exists.
