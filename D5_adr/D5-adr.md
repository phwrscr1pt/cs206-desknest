# ADR-1: Keep door and Wi-Fi events in Postgres, and partition them before adding an index

Status: accepted, 2026-12-15. Team: Leo, Fay. Case 7, DeskNest.

## Context

`access_event` is our largest table and the only one whose size is a question. Everything else
in the schema is small and stays small.

What we measured on D3's seed, which covers 91 days:

| | measured |
|---|---|
| `access_event` rows | 174,150, or 1,914 a day |
| its size with indexes | 14 MB, so 83 bytes a row |
| the whole database | 41 MB |
| `shared_buffers` on the test server | 128 MB, which holds about 1.54 M of these rows |

Those four come from `D5_adr/table-sizes.sql`, recorded in `table-sizes.out.txt`.

What D1 §5 asks us to size for, which is a busy-day ceiling rather than the seeded rate:

| | D1 §5 |
|---|---|
| door and Wi-Fi events | 12,000 a day, 4.4 M a year |
| retention | 2 years for these events, 7 years for bookings, credits and payments |
| peak writes, everything together | under 10 a second |
| peak reads of the hottest query | designed for 10 a second |
| freshness: free rooms and credit balance | exact, in real time |
| freshness: utilisation, revenue and amenity reports | up to 24 hours old |

83 bytes a row puts a year at 365 MB and the two-year retention at 730 MB. So the table passes
the size of the cache at about 1.54 M rows, which at 12,000 a day is 128 days, and at the rate
D3 actually seeded is a little over two years.

One query reads this table: Q4, members who booked but never checked in. We measured an index
for it and did not keep it. At 5,392 kB, half the size of the table, the planner refused it on
the report over the whole period and scanned anyway: 48.713 ms without it against 53.866 ms with
it sitting there unused. Scoped to one location and one week the planner did take it, 3.223 ms
against 9.867 ms, but an earlier pair of runs of that same scoped query came out the other way
round, 31.3 ms against 19.5 ms. That is what a 10 MB table tells you when the answer depends on
what the cache happens to be holding, and it is the reason this decision is about the point at
which the table stops fitting, not about today.

## Options considered

**1. Postgres alone, one table, and partition by month when it stops fitting.**
Keeps one database, one backup, one set of credentials, one query language. Q4 joins
`access_event` to `booking` and `member`, which stays a plain join. Range partitioning on
`occurred_at` means the 2-year retention is `DROP TABLE` on an old partition rather than a
`DELETE` of millions of rows, and a report over one month reads one partition. Against it:
partitioning is a schema change we have not done before, and declarative partitioning was not in
the course, so we would be learning it under time pressure. It also does nothing for a workload
that needs the whole two years scanned at once, which no question of ours asks for.

**2. A separate analytics store: export `access_event` to Parquet and query it with DuckDB.**
This is the shape of HW3's Part C, so we have run it. DuckDB reads columns rather than rows,
which suits a count over one column of millions of rows, and the Parquet files are cheap to keep.
Against it: two stores to back up and keep in step, and a second query language for one question.
The deciding problem is freshness. D1 §5 allows reports to be up to 24 hours old, so a nightly
export would satisfy Q4, but Q4 is not the only reader of a member's recent events. Front desk
staff ask whether a member is in the building right now, and an export cannot answer that. We
would end up writing events to Postgres anyway and exporting a copy, which is the first option
plus a pipeline.

**3. Redis for the events, or for a "who is in the building" key.**
Would answer the real-time question in microseconds and absorb far more writes than we need.
Against it: our peak is under 10 writes a second, which is not a number that needs Redis, and the
events are an audit trail with a 2-year retention, so they have to be durable and queryable by a
join. Redis would be a cache in front of a problem we do not have, and a second thing to operate
when it is the only store for data that has to survive.

**4. A JSONB column instead of the composite key on `(space_id, location_id)`.**
Rejected earlier, during D2, and recorded here because it is the same question in a different
place. The events have exactly four fields and every one of them is read by a query. JSONB
would cost more bytes per row and lose the foreign keys that catch a door logging a room at the
wrong location, which is one of the rule tests in `work/d2-rule-tests.sql`.

## Decision

**Postgres alone.** No second store, no Redis, no JSONB.

The numbers do not reach any of the thresholds the S10 lab sheet gave for leaving one Postgres
server. Writes peak under 10 a second against its "thousands of writes per second", and a year
is 365 MB against its "hundreds of GB". Adding a second store would mean two backups to keep at
the same instant, and `company.credit_balance` has to equal the sum of its ledger, which is a
constraint that only holds inside one transaction in one database.

What we will do instead, in this order:

1. Today: no index on `access_event` beyond its keys, because we measured one and it did not earn
   its 5,392 kB.
2. When the table passes about 1.5 M rows: partition by month on `occurred_at`, so retention
   becomes dropping a partition and a monthly report reads one.
3. Only after partitioning: measure the Q4 index again, on a partition rather than on the whole
   table, and keep it if it earns itself then.

**Backups. RPO 1 minute, RTO 4 hours, met by a daily base backup plus WAL archiving.** The
recovery point has to be one instant across every table, because restoring to a point where a
debit survived and its booking did not breaks the invariant that `checks.sql` tests. A nightly
`pg_dump` cannot give that; point-in-time recovery can. At under 10 writes a second, one minute
of loss is at most a few hundred rows. Four hours is a third of a trading day, since every
location is open 08:00 to 20:00.

## Consequences

**Easier.** One database to back up, one set of credentials, one language. Q4 stays a join.
Every rule in D1 §6 stays enforceable by a constraint, because all the tables are in one place.

**Harder.** Any report that wants to scan the whole two years will get slower as the table grows,
and we have measured nothing at that size. Partitioning is a migration we have not rehearsed, and
by S12's rule it is an expand-and-contract job: create the partitioned table, write to both,
backfill in batches, switch reads, then drop the old table.

**To operate and watch.** Three things, and Fay owns them because Fay set up the database:
`pg_total_relation_size('access_event')` against 1.5 M rows and 128 MB, which is the trigger
below; that WAL archiving is actually running, because an archive nobody has restored from is a
hope and not a backup; and the seven invariants in `D3_data_queries/checks.sql`, which should all
read 0 after any restore.

**The downside we are accepting.** Our managed plan includes daily backups only, which is an RPO
of up to 24 hours, not the 1 minute written above. Point-in-time recovery is the paid tier. Until
someone upgrades the plan, the number in this ADR is the target and not the current state, and we
would lose up to a day of bookings and credit movements in a crash.

**What would make us revisit.** Any one of: `access_event` passing 1.5 M rows, which is when it
stops fitting in the cache; a question arriving that has to scan more than a month of events at
once; peak writes passing a few hundred a second, which is 30 times D1's estimate; or the
database passing about 100 GB, which is 100 years at the current rate and therefore not the one
to watch.

---

# ADR-2: Amenities as two tables, not a list on the room

Status: accepted, 2026-12-15. Optional second ADR, per the S12 workshop sheet.

## Context

The twist in case 7 is that each location offers different amenities and room equipment, and Q7
asks which amenities are most used. D3 measured 510 spaces across 3 locations, 9 amenities of
which 4 are attached to rooms, and 168 rows in `space_amenity`, which is exactly the
60 + 48 + 36 + 24 that Q7 reports.

## Options considered

**1. `amenity` plus `space_amenity`, a join table.** What we built. An amenity is named once, so
"whiteboard" cannot be spelled two ways, and Q7 groups by `amenity_id`. Against it: every
amenity question needs a join, and Q7's query is longer for it.

**2. A text array or JSONB list on `space`.** One column, no join, and the room's equipment reads
in one row. Against it: nothing stops `'whiteboad'` being inserted, and Q7 would then undercount
silently. We measured what that costs: Q7's own check counts the four amenities against the
seed's capacity rule without reading `space_amenity` at all, and gets 60, 48, 36 and 24, matching
the join's numbers exactly. That check only works because the amenity is a key rather than a
string.

## Decision

Two tables. The deciding reason is Q7: an amenity that can be misspelled cannot be counted, and
counting them is the question the case asks.

## Consequences

Location-wide amenities sit in `location_amenity`, a second join table, and those have no booking
attached, so they generate no usage signal. Q7 therefore cannot rank them, which is assumption 5
in D1 §7. If a later requirement needs free-text equipment
notes per room, those would be a column on `space` and not a new amenity row, because the point
of the join table is that its values are closed.
