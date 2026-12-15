# Task A — Three strongest objections, ranked

**Verdict:** Keep PostgreSQL alone and the link tables. Both are reasonable choices at DeskNest’s scale, but the ADR overstates what its evidence establishes.

## 1. The recovery promise is unsupported by the actual backup plan

> a nightly base backup plus continuous WAL archiving, so a point-in-time restore meets the 1-minute RPO for money rows, and a test restore once a month.

**Why:** The ADR admits a single point of failure but underestimates its consequences. The current managed plan does not provide the recovery mechanism being promised. Furthermore, no recovery time objective is specified, despite the lecturer explicitly requiring one.

**Evidence:**
- `NOTES.md`: daily backups only, up to **24 hours** of data loss. PITR requires the paid tier.
- `NOTES.md`: proposed RPO **1 minute**, RTO **4 hours**.
- `D1-requirements.md` §5: **7 years** of accounting retention.

**Change:** Make the recovery commitment conditional on enabling PITR. Specify both objectives, verify WAL archival delay, time a full restore against the four-hour target, check ledger consistency afterward and assign a recovery owner.

## 2. The decision incorrectly claims that a second store breaks transactional integrity

> Our numbers are two orders of magnitude below what one server handles (10 writes/s against "thousands", 2.2 GB a year against "hundreds of GB"), the reports may be 24 h old, and the critical write needs the booking and the credit debit in one transaction, which a second store would split.

**Why:** Neither proposed alternative requires splitting the booking and debit transaction. Redis serves availability searches. DuckDB receives analytical copies. PostgreSQL can remain authoritative for both transactional records under either architecture.

**Evidence:**
- `D1-requirements.md` §5: peak writes **under 10/s**, peak searches **0.5/s**, design searches **10/s**.
- `D3-performance.md`: Q1 **1.359 ms**, whole-period Q4 **48.713 ms**.

**Change:** Remove the transaction-splitting argument. Reject Redis because exact availability complicates cache consistency and measured search demand is low. Reject DuckDB because current reporting measurements do not justify another operational system.

## 3. The proposed performance monitoring and replica trigger are unreliable

> Watch Q1's p95 at 09:00 (`pg_stat_statements`), the size of `access_event`, how long the nightly reports take, and free disk.

**Why:** `pg_stat_statements` alone does not provide execution-time percentiles. The ADR also underestimates the admitted reporting contention risk by treating a single warm-cache measurement as evidence of peak-load headroom. Elapsed query time does not establish CPU utilisation, and crossing a latency threshold does not establish that reports caused it.

**Evidence:**
- `D3-performance.md`: **128 MB** shared buffers, **46,553** bookings, second-run measurements, parallel workers disabled.
- `D5-adr.md`: **1.4%** inferred core utilisation and **50 ms** p95 trigger.
- `D1-requirements.md`: **550,000 bookings/year**.

**Change:** Collect per-request latency histograms, test concurrent searches and writes alongside reports at projected scale, and investigate threshold breaches before introducing a replica.

# Task B — Workshop checklist

| # | Result | Reason |
|---|---|---|
| 1 | PASS | Includes measured volumes, projected rates and freshness requirements. |
| 2 | PASS | Three storage options, including PostgreSQL alone. |
| 3 | PARTIAL | Substantial trade-offs, but transactional and performance claims are overstated. |
| 4 | PARTIAL | Numbers support PostgreSQL, but part of the justification is invalid. |
| 5 | PARTIAL | Backups and monitoring appear, but ownership is blank and recovery provisioning is unresolved. |
| 6 | PASS | Explicitly acknowledges contention and single-server failure. |
| 7 | PASS | Concrete latency, volume, runtime and write-rate thresholds. |
| 8 | PARTIAL | Well structured, but unexplained acronyms, internal references and two ADRs hinder a three-minute review. |

# Task C — Cross-file discrepancies

| Subject | D5-adr.md | Other supplied file |
|---|---|---|
| Annual storage | **2.2 GB** workshop estimate or **0.55 GB** measured-size estimate | D1 §5: **0.6–1.1 GB**, including indexes. Different estimation methods need reconciliation. |
| Q4 freshness | **24 hours**, attributed to D1 | D1 §5 explicitly covers Q3, Q5 and Q7. Q4 is unspecified. |
| Recovery point | **Under 1 minute** for financial records, **15 minutes** for events | NOTES: proposed **1 minute** overall, without separate event target. |
| Recovery time | No RTO. **10 minutes** is an outage scenario. | NOTES: proposed **4 hours**. |
| Backup capability | Nightly base backup plus continuous WAL archiving | NOTES: current daily-only plan, **24-hour** potential loss. PITR costs extra. |
| Q7 scope | “every amenity name must be counted once,” discussing all **9** amenities | D1 §7.5 and NOTES: rank room equipment only. Location-wide amenities are excluded. |
| Retention wording | **2 years** events, **7 years** money | D1 §5 explicitly includes **bookings** alongside credits and payments for **7 years**. |
| Booking protection | Critical rule described as never double-booking a **room** | D1 §6 protects every **space**, including all **450 desks** and **60 rooms**. |

The D3 benchmark timings, seed counts and proposed **4.4 million-event** index reconsideration agree with D5. The seed’s lower daily volumes are explicitly distinguished from design ceilings, so they are not contradictions.