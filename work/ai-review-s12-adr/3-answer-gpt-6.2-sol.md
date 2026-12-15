## A. Three strongest objections, ranked

1. **The recovery target is unsupported.** “**Operate and monitor:** a nightly base backup plus continuous WAL archiving, so a point-in-time restore meets the 1-minute RPO for money rows, and a test restore once a month.” `NOTES.md` says the current managed plan has daily backups only, with up to **24 hours** of data loss. PITR requires a paid tier. The notes propose a **1-minute RPO and 4-hour RTO**, and neither archiving alone nor an untimed restore test proves those targets. State the current capability and target separately, confirm a PITR-capable plan, monitor WAL archival lag, and assign Leo or Fay to time restores and verify booking and ledger consistency. Confirm controller replay before relying on it for the **15-minute** event-loss target.

2. **The decision misstates what the alternatives split.** “Our numbers are two orders of magnitude below what one server handles (10 writes/s against "thousands", 2.2 GB a year against "hundreds of GB"), the reports may be 24 h old, and the critical write needs the booking and the credit debit in one transaction, which a second store would split.” Both alternatives leave the booking and debit in PostgreSQL. Redis introduces an availability consistency problem, while DuckDB introduces a reporting copy and a freshness obligation. `D1-requirements.md` specifies writes well under **10/s** and a Q1 design load of **10 reads/s**. `D3-performance.md` measured Q1 at **1.359 ms** on a warm seed, without concurrent load. Keep PostgreSQL alone, justify Redis rejection on exactness and DuckDB deferral on the current workload and copy overhead, and validate Q1 p95 under concurrent writes and reports at projected volumes.

3. **ADR-2 leaves the Q7 counting rule wrong or ambiguous.** “Q7 ranks amenities by booked hours, so every amenity name must be counted once.” `D1-requirements.md` §7.5 limits Q7 to room equipment, while `D5-adr.md` lists **9** amenity types, **10** location links and **168** equipment links. A foreign key validates the referenced ID. It neither prevents case variants in the catalog nor defines what Q7 counts. Specify that Q7 joins bookings to `space_amenity` only and counts each booking’s hours once per linked equipment type. Enforce unique space–amenity pairs and a case-insensitive unique catalog name.

## B. Workshop checklist

1. **PASS** — Gives daily volumes, peak and design rates, storage estimates, and freshness targets.
2. **PASS** — Compares PostgreSQL alone with Redis and DuckDB alternatives.
3. **PARTIAL** — Gives trade-offs for each option, but overstates Redis performance certainty and misrepresents the alternatives’ transaction boundaries.
4. **PARTIAL** — Workload figures support PostgreSQL alone, but generic server limits and warm single-query timings leave peak contention untested.
5. **PARTIAL** — Names backup and monitoring steps, but leaves ownership open, omits RTO, and assumes PITR capability.
6. **PASS** — Admits report contention and a single point of failure.
7. **PASS** — Names measurable triggers, including Q1 p95 above 50 ms and writes above 1,000/s.
8. **PASS** — The structure makes the choice, alternatives, and trade-offs easy to scan in three minutes.

## C. Cross-file discrepancies and omissions

- **Annual storage.** D5 gives **2.2 GB** by the workshop formula and **0.55 GB** using measured row sizes. D1 gives **0.6–1.1 GB including indexes** for the same **5.5 M rows/year**. The measured estimate rounds to D1’s low end. The workshop formula doubles the 200-byte figure that D1 already treats as inclusive of index entries.
- **Report freshness.** D5 explicitly assigns Q4 no-shows **24 hours** and attributes it to D1 §5. D1 §5 grants **24 hours** to utilisation, revenue, and amenity reports. D1 §2 calls for weekly no-shows without specifying their freshness.
- **Q7 scope.** D5 describes ranking amenities without excluding location-wide entries. D1 §7.5 and `NOTES.md` rank **room equipment only** and list location-wide amenities separately.
- **Recovery targets and capability.** D5 gives **under 1 minute** for money rows and **15 minutes** for events, and describes a **10-minute outage** without stating an RTO. `NOTES.md` proposes **1 minute RPO and 4 hours RTO**, with no separate event target, and records **up to 24 hours RPO** on the current daily-backup plan.
- **Open decisions.** `NOTES.md` lists payment `usd_rate` versus `exchange_rate`, the composite `access_event` foreign key, `team_plan` quantity, and the supporting `space` UNIQUE constraint. D5 records no decision on those four topics.
- **D3 measurements.** No conflicting D3 measurement found. D5’s **48.7 ms** rounds D3’s **48.713 ms**, and **4.4 M events** matches D3’s remeasurement threshold.