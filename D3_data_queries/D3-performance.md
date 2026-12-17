# D3 performance: what each index is worth

The plans are in `explain.out.txt`, produced by `explain.sql`, which measures without the indexes,
creates them, and measures again. Every query runs twice and the second run is the one quoted: the
first pays for pulling pages off disk, so it measures the cache.
Parallel workers are off so the two sides compare like with like.

Conditions: PostgreSQL 17.12, `shared_buffers` 128 MB, `work_mem` 4 MB. 46,553 bookings (3,840 kB),
174,150 access events (10 MB), 39,201 ledger rows.

## Why both numbers are quoted

The whole database fits in the cache on this machine, so a plan that touches 2,929 pages and one
that touches 108 can finish in nearly the same time: every page was already in memory and cost almost
nothing to fetch. Pages touched is the figure that still means something when the table grows past
what the cache holds, so both numbers are quoted below.

## Q3, utilisation of each meeting room per week

```
CREATE INDEX booking_space_time_confirmed
  ON booking (space_id, starts_at) INCLUDE (ends_at) WHERE status = 'confirmed';
```

| | before | after |
|---|---|---|
| plan for `booking` | Bitmap Index Scan on `booking_no_overlap`, then Bitmap Heap Scan | Index Only Scan, `Heap Fetches: 23` |
| pages touched | 2,929 | 108 |
| time | 3.801 ms | 3.309 ms |
| index size | | 1,688 kB |

Before the index the query already found its rows through a GiST index, the one the EXCLUDE
constraint builds. Finding them was cheap. Reading 4,728 booking rows out of the table was what cost. The index is partial because every row this query reads has `status = 'confirmed'`, and it
carries `ends_at` along, so almost every row is answered out of the index. `Heap Fetches: 23` is
what the plan reports: 23 rows still went to the table, the other 4,705 did not. 2,821 page reads
disappear.

The clock barely moves, and the reason is in the conditions above. D1 section 5 named this index
("index on (space, time)") for a table expected to grow by about 512 bookings a day.

## Q6, companies close to running out of credits

```
CREATE INDEX credit_tx_spend_time
  ON credit_transaction (created_at) WHERE kind IN ('booking', 'refund');
```

| | before | after |
|---|---|---|
| plan for `credit_transaction` | Seq Scan | Bitmap Index Scan, then Bitmap Heap Scan |
| rows examined | 39,201, of which 27,574 thrown away | 11,627 |
| pages touched | 630 | 655 |
| time | 5.366 ms | 1.593 ms |
| index size | | 832 kB |

This one is the opposite shape. Pages go slightly up, because a bitmap scan rechecks the rows it
finds, and the time still falls to a third. What the index saves is the work of looking at 27,574
rows only to discard them. The partial clause carries the `kind` test, so the index holds one month
of spending and nothing else.

## Q1, free meeting rooms: no index was added, and Q3's index makes it slower

Nothing had to be added for the query members run most. The EXCLUDE constraint that stops two
confirmed bookings overlapping needs a GiST index on `(space_id, tstzrange(starts_at, ends_at))` to
do its job, and the same index answers a search for a free room, so one index pays for both the rule
and the search.

That much we wrote before measuring it, and the measurement says something else as well. With Q3's
covering index in place the planner prefers that instead, and the query gets slower:

| | index the planner picks | rows read per space | time |
|---|---|---|---|
| with Q3's index present | `booking_space_time_confirmed` | 225 | 1.473 ms |
| with it dropped | `booking_no_overlap`, the GiST | 1 | 0.158 ms |

Both rows come from the same session and the same cache, with `ANALYZE` first and only the index
dropped between them, which is the only pair in `explain.sql` that changes one thing and nothing
else. Repeated on a second database built the same way: 1.309, 1.317, 1.337, 1.351, 1.358 ms with
the covering index against 0.175, 0.175, 0.180, 0.180 ms without it, discarding the first run on
each side because it pays for a cold index.

The reason is the middle column. The GiST index holds the time range, so the overlap test happens
inside the index and it returns the one booking that collides. A B-tree on `(space_id, starts_at)` has no
overlap operator; in the recorded plan it is searched on `space_id` alone, so it returns all 225 confirmed
bookings of that space and the anti-join throws them away. (A query that also said `starts_at <` the
requested end could narrow it; Q1 is written with the range overlap, which only the GiST can use.)

Two things are worth saying about why the planner picks the slower one, because both are visible in
`EXPLAIN` with costs on:

    Index Only Scan using booking_space_time_confirmed   (cost=0.41..5.48 rows=84)   actual rows=225
    Index Scan using booking_no_overlap                  (cost=0.29..8.30 rows=1)    actual rows=1

It compares 5.48 against 8.30 and takes the cheaper estimate. The GiST's estimate of one row is
exactly right; the covering index's estimate of 84 is under the real 225 by a factor of nearly three,
and it is the wrong one that wins.

And it only makes that choice once the table has statistics. On a database seeded but never analyzed
the planner picks the GiST and happens to be right, at 0.171 to 0.180 ms. `ANALYZE` is what moves it
to the covering index and to 1.3 ms. That matters because autovacuum will analyze the table on its
own, so this is the choice the database will settle on in production rather than an artefact of our
test.

We keep Q3's index, and the trade belongs in writing rather than hidden: it costs Q1 about 1.3 ms
and saves Q3 2,821 page reads. Time is the cheap thing here, because the table is in cache; pages
are what will still be true when it is not. If Q1's latency ever matters more than Q3's page count,
the fix is to drop the covering index, not to add anything.

## Q4, members who booked but never checked in: an index measured and refused

The obvious index is `access_event (member_id, location_id, occurred_at)`, and it costs 5,392 kB
against a table of 10 MB.

| | without | with |
|---|---|---|
| whole period | 63.295 ms | 57.720 ms, planner ignores the index and scans anyway |
| one location, one week | 11.372 ms | 3.995 ms, planner uses it |

Over the whole period the planner is right to refuse: the query already touches most of both tables,
and one pass over 174,150 rows beats 39,170 lookups. Both sides of that row run the same plan, a
`Seq Scan on access_event`, so the 5.6 ms between them is one run differing from another rather than
the index doing anything. Scoped to a week it does help. An earlier pair
of single runs of that same scoped query came out the other way round, 31.3 ms with the index
against 19.5 ms without, which is the kind of disagreement a 10 MB table produces when the answer
depends on what the cache is holding.

So the index is not kept: half the size of the table it sits on, to move a weekly report from about
11 ms to about 4 ms, with every access event paying for the write. D1 section 5 expects this table
to reach 4.4 M rows a year. That is when to add it, and when to run the measurement again.
