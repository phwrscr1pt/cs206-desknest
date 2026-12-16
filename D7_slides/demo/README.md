# DeskNest live demo (defence, Fri 18 Dec)

The brief: 15 minutes, every member speaks, "a live demo is expected". Its suggested flow is case and
requirements 2 min, schema 4, **live query demo 3**, **critical write 3**, architecture 3. Everything here
was run end to end on 16 Dec (PostgreSQL 17.12 in Docker, Bangkok time).

## Timeline

| Time | Screen | What happens |
|---|---|---|
| 0:00–2:00 | slides 1–3 | the case, the eight questions, the numbers |
| 2:00–6:00 | slides 4–5 | schema, the four things that cannot happen, normal form |
| 6:00–9:00 | **terminal** | `\i D7_slides/demo/1-queries.sql`, one section at a time (below) |
| 9:00–12:00 | slide 6, then **two terminals**, then slides 7–8 | the critical write, live from two sessions |
| 12:00–15:00 | slides 9–12 | indexes (recorded numbers, not live), the decision, what we got wrong |

## Part 1: the data answers, and the database refuses (6:00–9:00)

In one terminal: `\i D7_slides/demo/1-queries.sql`. It prints five sections:

1. **46,553 bookings over 91 days**, built from empty in seconds.
2. **Q1** for a member: eight free meeting rooms at BKK Sukhumvit, Thu 17 Dec 10:00–12:00.
3. **Seven invariants, all 0** (the first statement of `checks.sql`).
4. **The database refuses:** a 03:00 booking (the opening-hours trigger) and the same room twice (the
   EXCLUDE constraint). Each try is rolled back.
5. **Row-level security:** the owner sees 46,553 bookings; member 2958 sees 28, and one member row.

## Part 2: two members press Book on the same room (9:00–12:00)

Two terminals side by side. Room 8A, Fri 18 Dec 14:00–15:00, members 1 and 3 of Company 001 (1,353 credits).

1. Left: `\i D7_slides/demo/2a-session-a.sql` — booked and charged, **not committed**.
2. Right: `\i D7_slides/demo/2b-session-b.sql` — it **waits** (the cursor just sits there). Say why.
3. Left: `COMMIT;` — right fails at once: `conflicting key value violates exclusion constraint "booking_no_overlap"`.
4. Either: `\i D7_slides/demo/2c-after.sql` — one booking, one debit of −16, balance 1,353 → 1,337.

Then slides 7–8: the recorded runs (`D4_critical_write/two-session-test.out.txt`). Do not run test 4 or 5
live: which session Postgres cancels, and how many deadlocks pgbench finds, change on every run.

## If she asks

`\i D7_slides/demo/3-if-asked.sql` holds four ready answers, each rolled back: cancelling gives the 16
credits back; a 19:00 → 07:00 booking is refused; a manager sees only their location; `\d booking`.
"Rebuild it now": `bash D7_slides/demo/0-prepare.sh` (12 s on Leo's Mac in Docker; 3.3 s was measured
on Homebrew PostgreSQL). EXPLAIN: show slide 9's recorded numbers; live plans depend on the machine's
statistics and did not match `explain.out.txt` in Docker.

## Setup

**The night before, on Leo's Mac, the laptop that goes on the projector (every step was tested there on 16 Dec):** Docker Desktop running;
`docker pull postgres:17` (so nothing needs Wi-Fi on the day); `bash D7_slides/demo/0-prepare.sh`;
rehearse parts 1 and 2 against a timer; take a screenshot of each part's output as the fallback.

**Ten minutes before:** `bash D7_slides/demo/0-prepare.sh` again (it is also the reset: part 2 commits a
booking). Open two terminal windows, font large (Cmd +), and in each:

```bash
export PGHOST=127.0.0.1 PGPORT=55432 PGUSER=postgres PGPASSWORD=demo; psql -X -d desknest
```

Slides open in another window; switch with Cmd-Tab.

**If Docker or the laptop fails:** open the recorded outputs instead — `D3_data_queries/queries.out.txt`,
`D3_data_queries/checks.out.txt`, `D4_critical_write/two-session-test.out.txt` — and the screenshots.
Say that it is a recording.

When done: `docker stop desknest-demo`.
