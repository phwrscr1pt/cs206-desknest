# S12 workshop (Checkpoint 2): what we did, step by step

The sheet's goal: "By the end of today, every team has a reviewed draft of D5 (the ADR) and knows which queries and
tests remain before Thursday 17:00." 70 minutes in teams, feedback only.

## Step 1. Numbers on our case: done

All seven numbers are in ADR-1's Context table (`D5-adr.md`). Two are assumptions the team chose, listed in D1 §7: that the doors
keep working while the database is down, and RPO 1 minute / RTO 4 hours (from Fay's ADR and `NOTES.md`).

## Step 2. Every place we chose something: done

| Decision | What we chose | Where |
|---|---|---|
| Postgres alone, or a second store (Redis, DuckDB) | Postgres alone | **ADR-1** (the brief requires one decision of this kind) |
| Where the twist lives (amenities, room equipment) | link tables, not JSONB | **ADR-2** |
| How the critical write is made safe | one statement inserts the booking and its debit; `EXCLUDE` on (space, time range) stops overlaps; `CHECK (credit_balance >= 0)` plus a trigger on the company row stops overdrafts, and a second debit waits on that row. Deadlock turned out to be possible two ways: booking two rooms in opposite order, so a multi-room booking inserts them ordered by `space_id`, and two overlapping bookings of ONE room, because Postgres writes the index entry before it runs the exclusion check. The second one means the client retries on SQLSTATE 40P01 | D1 §6; **D4, six tests, two of them from two sessions at once** |
| Managed or self-hosted | managed; PITR bought before real bookings, 24 h accepted while it is a course project (decided 15 Dec) | ADR-1, Consequences |
| What we cache | nothing: Q1 and Q2 must be exact | D1 §5, ADR-1 option 2 |
| What we keep, what we delete | events 2 years; bookings, credits, payments 7 years; monthly partitions only past 50 M events | D1 §5, ADR-1 |
| Deliberate denormalisation | `company.credit_balance`, kept by a trigger; the ledger is append-only | D2-normal-form.md |
| Indexes | Q3 covering and partial, Q6 partial, Q4's index measured and refused | D3-performance.md |
| Opening hours | not in the schema yet; a trigger was tried in the S12 AI pair block | `work/ai-pair-s12/` |
| Still open (from `NOTES.md`) | `usd_rate` on payment against the `exchange_rate` table; the composite FK on `access_event`; a quantity on `team_plan`; the second UNIQUE on `space` | not decided |

The most important is ADR-1; ADR-2 is the optional second.

## Step 3. ADR-1: done

`D5-adr.md`. Two drafts were written independently and picked the same two decisions: Claude's, in Leo's session
(`dd3ddc0`, committed from Leo's account `phwrscr1pt` with the trailer `Agent: claude-code`), and Fay's (`0b477b8`,
account `khawtomkung`). The merge (`c5e34ee`) kept **Claude's draft as the base**, with six additions drawn from Fay's,
which most of its 24 new lines are. Its message, and an earlier version of this note, name the two the other way round.
Of the merged file's 117 non-blank lines, 88 are identical to a line of `dd3ddc0`, 5 to a line of `0b477b8`, and 24
were written during the merge. `git blame` agrees: 85 lines from `dd3ddc0`, 8 from `0b477b8`, 24 from `c5e34ee`.
To check, non-blank lines by commit:
`git blame -s c5e34ee -- D5_adr/D5-adr.md | grep -vE '^\^?[0-9a-f]+ +[0-9]+\) *$' | cut -c1-7 | sort | uniq -c`
gives 85 `dd3ddc0`, 24 `c5e34ee`, 8 `0b477b8`; and `git log -1 --format='%an %(trailers)' dd3ddc0` shows who committed
the base. The fixes from step 4 were then made to the merged text. It meets the sheet's three rules: three real options including Postgres alone, a number or a
measurement behind each claim, and named downsides and revisit triggers.

## Step 4. AI sparring and review: 4.1 done, 4.2 and 4.3 did not happen

**4.1, AI objections.** Two models from a different family to the draft's author, `gpt-6.3-astra` and
`gpt-6.2-sol`, were given the draft and the files its numbers come from (`work/ai-review-s12-adr/`). Each objection was
checked against the files or by running Postgres before we kept it:

| Objection | From | Checked | What we did |
|---|---|---|---|
| The 1-minute RPO is not what our managed plan gives (daily backups = up to 24 h), and there is no RTO | both | `NOTES.md` says so | RPO 1 min and RTO 4 h stated, with the 24 h truth until PITR is bought; restore test timed and followed by `checks.sql` |
| "A second store would split" the booking and its debit: neither alternative does, because Postgres keeps both | both | true of options 2 and 3 as we wrote them | argument removed; the decision now rests on exactness and the cost of a second copy |
| `pg_stat_statements` cannot give Q1's p95 | astra | its columns on PostgreSQL 17: total, min, max, mean, stddev, no percentiles | p95 from the application's request log; mean and max from `pg_stat_statements` |
| The foreign key does not stop `'projector'` and `'Projector'` both existing; Q7 counts room equipment only | sol | both inserted under `UNIQUE (name)`; D1 assumption 5 | ADR-2 corrected; the unique index on `lower(name)` was added on 16 Dec |
| Smaller mismatches: Q4's freshness was not in D1; retention said "money" where D1 says bookings, credits and payments; D1's own storage estimate was missing | both | D1 §2 and §5 | all three fixed |
| Load-test searches, writes and reports together at projected volume | astra | right, but beyond this project | not done; the two estimates it questions (1.6 s, 14 ms per second) are labelled as inferences |

**Checklist** (the sheet's 8 points). The two models graded draft v1; the v2 column is our own grade after the fixes.
No other team graded it.

| # | Check | astra (v1) | sol (v1) | after the fixes |
|---|---|---|---|---|
| 1 | Real numbers in the context | PASS | PASS | PASS |
| 2 | Two options, one "Postgres only" | PASS | PASS | PASS |
| 3 | Honest pros and cons | PARTIAL | PARTIAL | PASS: the wrong transaction argument is gone |
| 4 | Decision follows from the numbers | PARTIAL | PARTIAL | PASS |
| 5 | Operations: backups, monitoring, who fixes it | PARTIAL | PARTIAL | PASS: Leo owns backups and restores, Fay monitoring (decided 15 Dec) |
| 6 | A downside admitted | PASS | PASS | PASS |
| 7 | A trigger to revisit | PASS | PASS | PASS |
| 8 | An outsider understands it in 3 minutes | PARTIAL | PASS | ? (terms now defined; only another team can say) |

**4.2 Swap with another team** and **4.3 the lecturer's round**: neither happened for this ADR. The two AI
reviews above stood in for the peer swap, and our Checkpoint 2 consultation is on no recording (D6 entry 1).

## What we did before Thursday 17:00

- **Decided 15 Dec:** who fixes it, and PITR before real bookings (ADR-1, Consequences). **Assumption we keep:**
  door controllers buffer their events while the database is down (marked as an assumption in ADR-1's Context).
- **D4:** done. Re-run from GitHub on a fresh PostgreSQL 17, its tests ended in the same states as the recorded run.
  Two tests were added after that re-run: test 0, an individual member, who gets a booking and no debit, and test 5,
  which shows that two overlapping bookings of one room can deadlock inside the exclusion check. Test 5 needs
  `pgbench` and is skipped when it is absent. The claim that a single-booking write could not deadlock was wrong and
  is corrected in `D4-critical-write.md`, `NOTES.md` and `D7_slides/defence-notes.md`.
- **D3:** done. `seed.sql` now pins its time zone; on a UTC server and on America/New_York, `checks.out.txt` and
  `queries.out.txt` reproduce exactly (D6 entry 9).
- **D2:** done. The `lower(name)` index (ADR-2) is `D2-schema.sql` line 59 and rule test 30, and the rule tests
  were re-run: 34 PASS (`work/d2-rule-tests.out.txt`). `D2-schema.png` is still the 15 Dec export; the 14 tables
  and their keys have not changed since, only the `amenity` index and some table notes.
- **D5:** cut to two pages, 1,086 words. ADR-2 stays, although the sheet marks it optional, because Q7 is one of
  the eight questions and the link tables are the decision behind it.
- **D7:** done. 12 slides, `D7-slides.html` and the PDF printed from it; the spoken answers are in
  `D7_slides/defence-notes.md`.
