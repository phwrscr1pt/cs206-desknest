# D7. Defence slides

12 slides for 15 minutes, so about 75 seconds each. One `##` is one slide. Speaker splits are a
suggestion; the individual questions are 15 marks and go to either of us about any slide, so both
of us need every number here.

Every figure on these slides comes from a file in this repository. The file is named under the
slide so it can be opened if she asks.

---

## 1. DeskNest: three cities, two kinds of space, credits

Case 7. A co-working network in Bangkok, Singapore and Barcelona. Members book desks and meeting
rooms. Companies buy credits and their staff spend them.

The twist is amenities: rooms have different equipment, and people search by what they need.

510 spaces, 4,000 members, about 300 companies. Three time zones and four currencies.

*Source: D1_requirements/D1-requirements.md sections 1 and 5*

---

## 2. The eight questions, and who asks each one

| | Question | Who |
|---|---|---|
| Q1 | Free meeting rooms in a location for a time range | member |
| Q2 | Credit balance per company | company admin |
| Q3 | Utilisation of each room per week | location manager |
| Q4 | Members who booked but never checked in | location manager |
| Q5 | Revenue per location, local currency and USD | finance |
| Q6 | Companies close to running out of credits | finance |
| Q7 | Most used amenities | location manager |
| Q8 | Average booking length by room size | location manager |

Each one has a written definition, because most of them have more than one reasonable reading.
"Never checked in" means a confirmed, finished booking with no door or Wi-Fi event by that member
at that location from 15 minutes before the start to the end.

Every "who" in that column is also a database role. Row-level security shows each one only its own
rows: a location manager sees one location, a member their own bookings, and finance no personal
data. 45 tests check it.

*Source: D1 section 4, D2_schema/D2-access.md*

---

## 3. The numbers the design is sized for

| | Figure |
|---|---|
| Bookings | 1,500 a day, 550,000 a year |
| Door and Wi-Fi events | 12,000 a day, 4.4 M a year, the largest table |
| Reads | 7,500 searches a day, peak 0.5/s, designed for 10/s |
| Writes | peak well under 10/s |
| Storage | 0.6 to 1.1 GB a year with indexes |
| Freshness | free spaces and balances exact; reports may be 24 h old |
| Retention | money 7 years, events 2 years |

These are ceilings for a busy day, not typical days. The seed runs at about 40% of the booking
ceiling, which is where its 46,553 bookings over 91 days come from.

The storage line is the one that decides the ADR.

*Source: D1 section 5*

---

## 4. The schema: 14 tables, and four things that cannot happen

`D2-schema.sql` runs on an empty database and creates 14 tables. The constraints are the design,
not decoration:

- Two bookings cannot overlap in one space. `EXCLUDE USING gist (space_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&)`
- A company's credit balance cannot go below zero. `CHECK (credit_balance >= 0)`
- A booking cannot end before it starts, and cannot run longer than 12 hours, which is one
  opening day. `CHECK (ends_at > starts_at)` and `CHECK (ends_at - starts_at <= interval '12 hours')`
- A door or Wi-Fi event cannot put a space at a location it does not belong to. The foreign key is
  on the pair: `FOREIGN KEY (space_id, location_id) REFERENCES space (space_id, location_id)`

The range is `[)`, half open, so 10:00 to 11:00 and 11:00 to 12:00 do not collide. We tested that
boundary rather than assuming it.

*Source: D2_schema/D2-schema.sql, work/d2-rule-tests.sql*

---

## 5. Normal form, and the one derived value we keep on purpose

Third normal form. The one real departure is small and tolerated: `location.currency_code` follows
from `country_code`, and a country table would add a join to every revenue query for three locations.

`company.credit_balance` is the sum of `credit_transaction`, so it is derived data. It does not
break 3NF, because it depends only on the key, `company_id`: it is redundancy we keep on purpose, because Q2 must be exact and real time, and because the overdraft check has to be a
`CHECK` on a single row to be enforced by the database. A trigger keeps it in step with the ledger
inside the same transaction.

The ledger is append only. The balance is the cache.

This is the trade we would be asked about, so we say it first: a derived column can drift, and the
protection against drift is that both writes are in one transaction and `checks.sql` reconciles
them.

*Source: D2_schema/D2-normal-form.md, D3_data_queries/checks.sql*

---

## 6. The critical write: one statement, not two

Two members ask for the same room at the same moment. Exactly one must succeed, and the credits
must move with the booking or not at all.

```sql
WITH new_booking AS (
    INSERT INTO booking (space_id, member_id, starts_at, ends_at)
    VALUES (...) RETURNING booking_id, space_id, member_id, starts_at, ends_at
)
INSERT INTO credit_transaction (company_id, booking_id, kind, delta)
SELECT m.company_id, nb.booking_id, 'booking', -(...)
FROM new_booking nb JOIN member m USING (member_id) JOIN space sp USING (space_id)
WHERE m.company_id IS NOT NULL;
```

One statement, so the debit cannot exist without its booking. The `WHERE` is the individual
member: they pay by card, so no credits move.

*Source: D4_critical_write/critical-write.sql*

---

## 7. What happened when we ran it from two sessions at once

| | Result |
|---|---|
| Test 0, an individual member | 1 booking, 0 debits, balance untouched |
| Test 1, same room, overlapping times | B waited, then was refused by the exclusion constraint. 1 booking, 1 debit |
| Test 2, 20 credits, two one-hour bookings | B waited on the company row, then the balance check refused `-20`. 1 booking |
| Test 3, one booking of 30 credits against 20 | rolled back. 0 bookings, balance still 20 |

Test 1 is the interesting one. B did not fail on arrival. It asked at 11:20:07.694, waited while A
held its transaction, and was refused at 11:20:09.697, one millisecond after A committed. A third
session watching `pg_blocking_pids()` named the pair.

*Source: D4_critical_write/two-session-test.out.txt*

---

## 8. The deadlock we only found because we measured

We wrote in the first draft that a single booking per transaction could not deadlock, because it
takes one range lock and one company row lock, so two sessions queue instead of forming a cycle.

That was wrong. Postgres writes a booking's index entry before it runs the exclusion check, so two
sessions can each write theirs, then each wait for the other inside that window.

```
deadlocks before: 0
transactions processed: 5,311
deadlocks after:  29
```

About one in 200. Correctness is not affected, because Postgres cancels one side and the room ends
with one booking. The consequence is that the application must retry on SQLSTATE 40P01, not only
on the overlap error.

*Source: D4_critical_write/test5-deadlock-race.sql and the recorded run*

---

## 9. The two queries we indexed, before and after

Q3, utilisation per room per week. `booking (space_id, starts_at) INCLUDE (ends_at) WHERE status = 'confirmed'`

| | before | after |
|---|---|---|
| pages touched | 2,929 | 108 |
| time | 3.801 ms | 3.309 ms |

Q6, companies close to running out. `credit_transaction (created_at) WHERE kind IN ('booking','refund')`

| | before | after |
|---|---|---|
| rows examined | 39,201, of which 27,574 discarded | 11,627 |
| time | 5.366 ms | 1.593 ms |

Opposite shapes. Q3 nearly stops opening the table, `Heap Fetches: 23` out of 4,728 rows, and the
clock hardly moves because the table is 3.8 MB and already in a 128 MB cache. Q6 keeps its pages but stops
looking at 27,574 rows to throw them away, and the time falls to a third.

*Source: D3_data_queries/D3-performance.md, explain.out.txt*

---

## 10. One index we measured and did not keep

Q4, members who booked and never checked in, over `access_event`, 174,150 rows.

The index would be 5,392 kB on a 10 MB table. Over the whole period the planner refuses it and
scans anyway, so both sides run the same plan and the 63.295 against 57.720 ms between them is one
run differing from another. Limited to one week it is used and faster, 3.995 ms against 11.372 ms,
but an earlier run of that same comparison measured it the other way round, 31.3 ms against
19.5 ms.

So we did not keep it, and we wrote down why: at this size the pages it would save are already in
the cache, so they cost CPU, not disk reads. The note says when to revisit, which is when the
table stops fitting.

Q1 needed no index at all, and measuring that turned up something we had not expected. The GiST
index the exclusion constraint builds to stop double bookings answers the free-room search in
0.158 ms. Q3's covering index makes it **about eight times slower**, 1.473 ms (repeated: 1.31 to 1.36
against 0.175 to 0.180 ms). In the recorded plan it filters the time range after the index, so it reads
all 225 confirmed bookings of the space, where the GiST tests the overlap inside the index and returns
the one that collides.

The planner prefers it anyway, and the costs say why: 5.48 for 84 estimated rows against 8.30 for
1, where the GiST's estimate of 1 is exact and the covering index's 84 is a third of the real 225.
It only makes that choice once the table is analyzed, which is the state production will be in.

We keep Q3's index and say the trade out loud.

*Source: D3-performance.md*

---

## 11. The decision: Postgres alone, and why it is not obvious

Three options: Postgres alone, Postgres with Redis in front of the room search, Postgres with the
events copied to DuckDB for the reports.

We chose Postgres alone, on the numbers. 0.6 to 1.1 GB a year against the lab sheet's "hundreds of
GB" threshold, and writes under 10 a second against "thousands".

Redis is out because Q1 and Q2 must be exact, and a cache of free rooms is a cache of the thing
that must never be stale. DuckDB is not ruled out by freshness, since D1 allows those reports to be
24 hours old. It is ruled out by the copy of `booking` it would need, which puts two copies of the
table the critical write depends on.

The second decision is the twist: amenities live in link tables, not JSONB, because Q7 groups by
them and a foreign key is what keeps the names from drifting.

Recovery: RPO 1 minute and RTO 4 hours, by point-in-time recovery, because the credit balance must
match its ledger, so every table has to come back to the same instant.

We name when to revisit: `access_event` past 100 MB, writes past 1,000 a second, a report over 10
seconds.

*Source: D5_adr/D5-adr.md, D5_adr/table-sizes.out.txt*

---

## 12. What we got wrong, and how we found it

Nothing here is right because it ran. Every answer has a second query that reaches it another way
and lands on the same number, and `checks.sql` holds seven invariants that must all read zero.

Four things we had written were wrong, and we found each by checking rather than by rereading:

- Two of the eight answers were wrong. Q6 divided a balance by a spend rate measured to a different
  date; Q3 started `FROM booking`, which silently hid the 26 room-weeks of 780 that had no bookings
  at all, the rooms a manager most wants to see.
- The deadlock claim on slide 8.
- An ADR argument that rested on a requirement we had invented, a front desk asking who is in the
  building. It is in none of our documents, so it came out.
- An arithmetic slip: 128 MB of cache is 134,217,728 bytes, not 128,000,000.

`D6-ai-log.md` has 16 entries against the 5 the brief asks for. Two models from a different family
reviewed the ADR and found the transaction argument we had made that was simply false.

*Source: D6_ai_log/D6-ai-log.md, D5_adr/S12-workshop.md*
