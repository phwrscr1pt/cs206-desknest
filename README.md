# DeskNest — CS206 final project (Case 7)

CS206BKK Basics of Databases · final project · team: Leo, Fay

In the commit history Leo is `phwrscr1pt` and Fay is `khawtomkung` (earlier commits of hers show as
`Khawfang`). Who did which part is in `D6_ai_log/D6-ai-log.md` and, for the ADR, in
`D5_adr/S12-workshop.md` step 3.

Co-working spaces in Bangkok, Singapore and Barcelona: desks and meeting rooms rented by the hour, company team
plans with shared credits, door and Wi-Fi logs. The twist: each location offers different amenities, and each
room has different equipment.

## Deliverables

| | Files | Status |
|---|---|---|
| D1 Requirements | `D1_requirements/` | written for Checkpoint 1 (Mon 14 Dec); §7 lists the 5 assumptions the team chose |
| D2 Schema | `D2_schema/` | done: `D2-schema.sql`, `D2-schema.dbml`, `D2-normal-form.md`, and `D2-schema.png` from dbdiagram.io (15 Dec; the DBML matches the database: 14 tables, 69 columns, 20 FK columns. The picture is the 15 Dec export: same 14 tables and keys, without the `amenity` index added on 16 Dec). Access (16 Dec): `D2-access.sql` (one role per user type, row-level security on 10 tables, `book_space()`), `D2-access.md` (who sees what, and why), tested by `work/access-tests.sql`: 45 PASS. Opening hours and retired spaces (16 Dec): two triggers in `D2-schema.sql`, tested by `work/d2-rule-tests.sql` 24–29. Cancelling refunds the debit in full (16 Dec): trigger `booking_cancel_refund`, rule tests 31–33 and access test B17 |
| D3 Data and queries | `D3_data_queries/` | done: `seed.sql` (46,553 bookings over 91 days), `checks.sql`, `queries.sql` (the 8 questions, each with a second query that checks it), `indexes.sql`, `explain.sql`, `D3-performance.md`, and a recorded run beside each script |
| D4 Critical write | `D4_critical_write/` | done: `critical-write.sql` is the operation, `run.sh` runs six tests, two of them from two sessions at once, `two-session-test.out.txt` is the recorded run, `D4-critical-write.md` reads it |
| D5 ADR | `D5_adr/` | `D5-adr.md`: ADR-1 keeps door and Wi-Fi events in Postgres and says when to partition, ADR-2 is the amenity tables. `table-sizes.sql` and `q7-timing.sql` are where its numbers come from. `S12-workshop.md` is the Checkpoint 2 record: the AI objections and what changed. Cut to two A4 pages on 16 Dec (11 pt, 2 cm margins, 1,086 words); the long version with every number behind it is `D5-adr-full.md`. |
| D6 AI log | `D6_ai_log/` | 17 entries against the 5 the brief asks for; entry 1 says what Checkpoint 1 changed, entry 17 the two wrong numbers in D3 we found on 17 Dec |
| D7 Slides | `D7_slides/` | `D7-slides.pdf`: the 12 slides for the 15 minutes, printed from `D7-slides.html` (open the HTML in a browser to present: arrow keys move, F for full screen). The text spoken over each slide is `D7-slides.md`; every figure traced to the file named under the slide. `defence-notes.md` is the spoken answers to the questions she said she would ask |

Everything is due **Thu 17 Dec, 17:00**; the defence is Fri 18 Dec.

## Run the schema and its tests

Tested on PostgreSQL 17.12 in Docker. On an empty database:

```bash
docker run -d --rm --name desknest-pg -e POSTGRES_PASSWORD=x postgres:17
cat D2_schema/D2-schema.sql work/d2-rule-tests.sql | docker exec -i desknest-pg psql -U postgres -v ON_ERROR_STOP=1
```

Expected: 34 `PASS` lines and no error (`work/d2-rule-tests.out.txt` is a recorded run). Tests 24–29 are the
opening-hours and retired-space triggers added on 16 Dec, test 30 the unique index on `lower(amenity.name)`, and 31–33 the refund on cancel.
Without Docker: `psql -v ON_ERROR_STOP=1 -f D2_schema/D2-schema.sql -f work/d2-rule-tests.sql` on an empty database.

## Run the access rules and their tests

Run the next section first, which creates `desknest` and loads the schema and the seed. Then, as its owner:

```bash
psql -d desknest -v ON_ERROR_STOP=1 -f D2_schema/D2-access.sql       # roles, grants, row-level security
psql -d desknest -q -v ON_ERROR_STOP=1 -f work/access-tests.sql      # 45 PASS, every test rolled back
```

Expected: the lines in `work/access-tests.out.txt`. The roles belong to the server, not the database, so a second
database on the same server reuses them. D3's scripts run as the owner, which skips row-level security, so their
output does not change.

## Run the data and the eight questions

```bash
createdb desknest
psql -d desknest -v ON_ERROR_STOP=1 -f D2_schema/D2-schema.sql -f D3_data_queries/seed.sql
psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/checks.sql     # 7 invariants, all 0
psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/indexes.sql    # the 2 indexes D3 keeps
psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/queries.sql    # the 8 questions and their checks
psql -d desknest -f D5_adr/table-sizes.sql                            # the sizes ADR-1 is sized from
```

## Run the critical write from two sessions at once

This one makes its own database, called `d4`, and drops it again. It touches nothing else.

```bash
bash D4_critical_write/run.sh          # prints to the terminal
bash D4_critical_write/run.sh > D4_critical_write/two-session-test.out.txt 2>&1
```

The four D3 scripts are plain SQL with no psql backslash commands, so each also runs pasted into DBeaver.
`seed.sql` is deterministic (md5 of a key, no `random()`), and no query reads `now()`, so a rerun reproduces
the `.out.txt` beside each script.

## Folders

- One folder per deliverable: `D1_requirements/` … `D7_slides/`. Empty ones hold a `.gitkeep` until their files exist.
- `work/` — checks, not deliverables: the rule tests and their output; `questions-check.sql`, which runs the 8
  questions on a small sample (a schema check, not D3); `dbml-vs-schema.py`, which compares the DBML with the
  database; `ai-pair-s11/`, the S11 AI pair block (prompt, the AI's answer, the RLS fix, the re-attack).
- `D7_slides/demo/` — the live demo for the defence: `README.md` is the runbook (timeline, setup, fallbacks),
  `0-prepare.sh` builds a fresh database in Docker, and the `.sql` files are what is run in front of her.
- `explain/` — `D1-D2-explained.html`, a study page in Thai (open it in a browser). Rebuild it with
  `python3 -I explain/build_explained.py`.

## Working together

- Pull before you start, push when you stop; keep commits small.
- Any AI help that shaped the design or a query goes in `D6_ai_log/D6-ai-log.md`: the prompt, what was wrong, how it was checked.
