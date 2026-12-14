# D3 performance: what each index is worth

The plans are in `explain.out.txt`, produced by `explain.sql`, which drops the indexes, measures,
creates them, and measures again. Every query runs twice and the second run is the one quoted: the
first pays for pulling pages off disk, so it measures the cache.
Parallel workers are off so the two sides compare like with like.

Conditions: PostgreSQL 17.12, `shared_buffers` 128 MB, `work_mem` 4 MB. 46,553 bookings (3,840 kB),
174,150 access events (10 MB), 39,201 ledger rows.

## Why both numbers are quoted

The whole database fits in the cache on this machine, so a plan that touches 2,924 pages and one
that touches 90 can finish in nearly the same time: every page was already in memory and cost almost
nothing to fetch. Pages touched is the figure that still means something when the table grows past
what the cache holds, so both numbers are quoted below.

## Q3, utilisation of each meeting room per week

```
CREATE INDEX booking_space_time_confirmed
  ON booking (space_id, starts_at) INCLUDE (ends_at) WHERE status = 'confirmed';
```

| | before | after |
|---|---|---|
| plan for `booking` | Bitmap Index Scan on `booking_no_overlap`, then Bitmap Heap Scan | Index Only Scan, `Heap Fetches: 0` |
| pages touched | 2,924 | 90 |
| time | 3.509 ms | 3.100 ms |
| index size | | 1,688 kB |

Before the index the query already found its rows through a GiST index, the one the EXCLUDE
constraint builds. Finding them was cheap. Reading 4,720 booking rows out of the table was what cost. The index is partial because every row this query reads has `status = 'confirmed'`, and it
carries `ends_at` along so the query can answer out of the index alone, which is what `Heap Fetches:
0` means. 2,834 page reads disappear and the table is never opened.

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
| pages touched | 657 | 682 |
| time | 4.438 ms | 1.429 ms |
| index size | | 832 kB |

This one is the opposite shape. Pages go slightly up, because a bitmap scan rechecks the rows it
finds, and the time still falls to a third. What the index saves is the work of looking at 27,574
rows only to discard them. The partial clause carries the `kind` test, so the index holds one month
of spending and nothing else.

## Q1, free meeting rooms: no index was added

1.359 ms, `Index Scan using booking_no_overlap`.

This is the query members run most, and nothing had to be added for it. The EXCLUDE constraint that
stops two confirmed bookings overlapping needs a GiST index on `(space_id, tstzrange(starts_at,
ends_at))` to do its job, and that is the same index a search for a free room probes, so one index pays
for both the rule and the search.

## Q4, members who booked but never checked in: an index measured and refused

The obvious index is `access_event (member_id, location_id, occurred_at)`, and it costs 5,392 kB
against a table of 10 MB.

| | without | with |
|---|---|---|
| whole period | 48.713 ms | 53.866 ms, planner ignores the index and scans anyway |
| one location, one week | 9.867 ms | 3.223 ms, planner uses it |

Over the whole period the planner is right to refuse: the query already touches most of both tables,
and one pass over 174,150 rows beats 39,170 lookups. Scoped to a week it does help. An earlier pair
of single runs of that same scoped query came out the other way round, 31.3 ms with the index
against 19.5 ms without, which is the kind of disagreement a 10 MB table produces when the answer
depends on what the cache is holding.

So the index is not kept: half the size of the table it sits on, to move a weekly report from under
10 ms to under 4 ms, with every access event paying for the write. D1 section 5 expects this table
to reach 4.4 M rows a year. That is when to add it, and when to run the measurement again.
