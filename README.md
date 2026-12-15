# DeskNest — CS206 final project (Case 7)

CS206BKK Basics of Databases · final project · team: Leo, Fay

Co-working spaces in Bangkok, Singapore and Barcelona: desks and meeting rooms rented by the hour, company team
plans with shared credits, door and Wi-Fi logs. The twist: each location offers different amenities, and each
room has different equipment.

## Deliverables

| | Files | Status |
|---|---|---|
| D1 Requirements | `D1_requirements/` | written for Checkpoint 1 (Mon 14 Dec); 5 assumptions to confirm with the lecturer |
| D2 Schema | `D2_schema/` | written; **the PNG is still the first draft's picture**: paste the DBML into dbdiagram.io and export again |
| D3 Data and queries | `D3_data_queries/` | done: `seed.sql` (46,553 bookings over 91 days), `checks.sql`, `queries.sql` (the 8 questions, each with a second query that checks it), `indexes.sql`, `explain.sql`, `D3-performance.md`, and a recorded run beside each script |
| D4 Critical write | `D4_critical_write/` | not started |
| D5 ADR | `D5_adr/` | not started (draft for Checkpoint 2, Tue 15 Dec) |
| D6 AI log | `D6_ai_log/` | 5 entries, which is what the brief asks for; entry 1's result cell still waits on the Checkpoint 1 feedback |
| D7 Slides | `D7_slides/` | not started |

Everything is due **Thu 17 Dec, 17:00**; the defence is Fri 18 Dec.

## Run the schema and its tests

Tested on PostgreSQL 17.12 in Docker. On an empty database:

```bash
docker run -d --rm --name desknest-pg -e POSTGRES_PASSWORD=x postgres:17
cat D2_schema/D2-schema.sql work/d2-rule-tests.sql | docker exec -i desknest-pg psql -U postgres -v ON_ERROR_STOP=1
```

Expected: 24 `PASS` lines and no error (`work/d2-rule-tests.out.txt` is a recorded run).
Without Docker: `psql -v ON_ERROR_STOP=1 -f D2_schema/D2-schema.sql -f work/d2-rule-tests.sql` on an empty database.

## Run the data and the eight questions

```bash
psql -d desknest -v ON_ERROR_STOP=1 -f D2_schema/D2-schema.sql -f D3_data_queries/seed.sql
psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/checks.sql     # 7 invariants, all 0
psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/indexes.sql    # the 2 indexes D3 keeps
psql -d desknest -v ON_ERROR_STOP=1 -f D3_data_queries/queries.sql    # the 8 questions and their checks
```

The four D3 scripts are plain SQL with no psql backslash commands, so each also runs pasted into DBeaver.
`seed.sql` is deterministic (md5 of a key, no `random()`), and no query reads `now()`, so a rerun reproduces
the `.out.txt` beside each script.

## Folders

- One folder per deliverable: `D1_requirements/` … `D7_slides/`. Empty ones hold a `.gitkeep` until their files exist.
- `work/` — checks, not deliverables: the rule tests and their output; `questions-check.sql`, which runs the 8
  questions on a small sample (a schema check, not D3); `dbml-vs-schema.py`, which compares the DBML with the
  database; `ai-pair-s11/`, the S11 AI pair block (prompt, the AI's answer, the RLS fix, the re-attack).
- `explain/` — `D1-D2-explained.html`, a study page in Thai (open it in a browser). Rebuild it with
  `python3 -I explain/build_explained.py`.

## Working together

- Pull before you start, push when you stop; keep commits small.
- Any AI help that shaped the design or a query goes in `D6_ai_log/D6-ai-log.md`: the prompt, what was wrong, how it was checked.
