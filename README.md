# DeskNest — CS206 final project (Case 7)

CS206BKK Basics of Databases · final project · team: Leo, Fay

Co-working spaces in Bangkok, Singapore and Barcelona: desks and meeting rooms rented by the hour, company team
plans with shared credits, door and Wi-Fi logs. The twist: each location offers different amenities, and each
room has different equipment.

## Deliverables

| | Files | Status |
|---|---|---|
| D1 Requirements | `D1-requirements.md` | written for Checkpoint 1 (Mon 14 Dec); 5 assumptions to confirm with the lecturer |
| D2 Schema | `D2-schema.sql`, `D2-schema.dbml`, `D2-schema.png`, `D2-normal-form.md` | written; **the PNG is still the first draft's picture**: paste the DBML into dbdiagram.io and export again |
| D3 Data and queries | — | not started |
| D4 Critical write | — | not started |
| D5 ADR | — | not started (draft for Checkpoint 2, Tue 15 Dec) |
| D6 AI log | `D6-ai-log.md` | 4 entries (the brief asks for at least 5) |
| D7 Slides | — | not started |

Everything is due **Thu 17 Dec, 17:00**; the defence is Fri 18 Dec.

## Run the schema and its tests

Tested on PostgreSQL 17.12 in Docker. On an empty database:

```bash
docker run -d --rm --name desknest-pg -e POSTGRES_PASSWORD=x postgres:17
cat D2-schema.sql work/d2-rule-tests.sql | docker exec -i desknest-pg psql -U postgres -v ON_ERROR_STOP=1
```

Expected: 24 `PASS` lines and no error (`work/d2-rule-tests.out.txt` is a recorded run).
Without Docker: `psql -v ON_ERROR_STOP=1 -f D2-schema.sql -f work/d2-rule-tests.sql` on an empty database.

## Folders

- `work/` — checks, not deliverables: the rule tests and their output; `questions-check.sql`, which runs the 8
  questions on a small sample (a schema check, not D3); `dbml-vs-schema.py`, which compares the DBML with the
  database; `ai-pair-s11/`, the S11 AI pair block (prompt, the AI's answer, the RLS fix, the re-attack).
- `explain/` — `D1-D2-explained.html`, a study page in Thai (open it in a browser). Rebuild it with
  `python3 -I explain/build_explained.py`.

## Working together

- Pull before you start, push when you stop; keep commits small.
- Any AI help that shaped the design or a query goes in `D6-ai-log.md`: the prompt, what was wrong, how it was checked.
