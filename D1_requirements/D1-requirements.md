# DeskNest — D1 Requirements

CS206 final project · Case 7 · Team: Leo, Fay · Schema: `D2-schema.sql`

## 1. The business
DeskNest runs co-working spaces in **Bangkok, Singapore and Barcelona**. Members rent hot desks, fixed
desks or meeting rooms **by the hour**. Companies buy **team plans with shared credits** that all their
members spend. Doors and Wi-Fi **log every entry**. **Each location offers different amenities, and each
room has different equipment.**

## 2. Users and what they do
| User | Does | Needs from the database |
|---|---|---|
| Member (of a company, or individual) | finds a free space, books, cancels, enters by door / Wi-Fi | free spaces now, a booking that can't clash |
| Company admin | buys a plan or tops up credits, watches the balance | the balance, always exact |
| Location manager | runs one location's spaces, amenities and equipment | weekly utilisation, no-shows |
| Finance | reports revenue | revenue per location, local currency and USD |
| Door and Wi-Fi system (a machine) | writes one event per entry or connection | fast inserts, all day |

## 3. The data we must store
Currencies and daily exchange rates to USD · locations (city, currency, time zone, opening hours) ·
spaces (type, capacity, credits and price per hour) · amenities, which ones each location offers and
which equipment each room has · companies, their plans and **every credit movement** · members ·
**bookings** (space, member, time range, status) · door and Wi-Fi events · payments.

## 4. The 8 questions
| # | Question | Input | Output | Definition we use |
|---|---|---|---|---|
| Q1 | Free meeting rooms in a location for a time range | location, start, end | room, capacity | no confirmed booking overlaps the range |
| Q2 | Credit balance per company | — | company, balance | the sum of all its credit movements |
| Q3 | Utilisation of each room per week | location, week | room, booked h, open h, % | confirmed booked hours ÷ opening hours that week (Mon–Sun, local time); meeting rooms, since "room" is the unit the question asks for. `checks.sql` reports all three space types |
| Q4 | Members who booked but never checked in | period | member, number of such bookings | a confirmed, finished booking with no door or Wi-Fi event by that member at that location from 15 min before the start to the end |
| Q5 | Revenue per location, local currency and USD | period | location, local amount, USD | money received (§7.3), converted at the latest rate on or before the local payment date |
| Q6 | Companies close to running out of credits | — | company, balance, credits/day, days left | fewer than 7 days of credits left at the last 30 days' net spend |
| Q7 | Most used amenities | period | amenity, booked hours | booked hours of the spaces that have the amenity |
| Q8 | Average booking length by room size | period | capacity, bookings, average minutes | confirmed meeting-room bookings, grouped by capacity |

## 5. Non-functional needs (our estimates)
| Need | Number | How we chose it | What it drives |
|---|---|---|---|
| Size | 3 locations × (20 meeting rooms + 150 desks) = **510 spaces** · **4,000 members** in ~300 companies + ~1,000 individuals | assumed for a mid-size network | small reference tables |
| Bookings (main event table) | **~1,500 / day** → ~550,000 / year | 60 rooms × ~5 bookings + ~1,200 desk bookings a day. This is a busy-day ceiling, not a typical day: 1,200 desk bookings over 450 desks is 2.7 per desk, which at a 3 h stay fills 93% of a desk's 12 opening hours on a working day. D3 seeds about 40% instead, which gave 46,553 bookings over 91 days (512 / day). The ceiling is what the indexes and the storage estimate are sized for. | index on (space, time) — D3 |
| Door and Wi-Fi events | **~12,000 / day** → ~4.4 M / year (largest table) | ~1,300 visits × ~9 events (doors and Wi-Fi reconnects). Like the row above this is a ceiling. D3 seeded 174,150 events over the same 91 days, 1,914 / day, which is 4.16 per confirmed booking: fewer visits, because the booking count is 40% of the ceiling, and fewer events per visit, because the seed writes one Wi-Fi event every 90 minutes where this estimate assumed a reconnect about twice as often. The 4.4 M is still what the storage estimate and the ADR are sized for. | the ADR (D5): Postgres or an analytics store |
| Credit movements · payments | ~1,100 / day · ~400 / day | ~75% of bookings are company bookings, so ~25% are paid by card (~375 / day), plus the plan purchases and top-ups companies make. Both follow the booking count, so D3's seed gives 431 and 128 a day for the same reason the row above is lower than its ceiling. | — |
| Reads | ~7,500 searches / day; peak ~0.5 / s at 08:30–09:30 local; **designed for 10 / s** | ~5 searches per booking. The peak assumes a quarter of a day's searches fall in that hour: 1,875 in 3,600 s ≈ 0.5 / s, counted as if all three locations peaked at once, which overstates it, since Barcelona's morning comes hours after Bangkok's. 10 / s is our headroom, 20× that peak, chosen rather than derived | Q1 must stay fast — D3 |
| Writes | peak well under **10 / s** in total | bookings + door events at 09:00 | far below one Postgres server's "thousands of writes per second" (S10 lab sheet) |
| Storage | about **0.6–1.1 GB / year** including indexes | ~5.5 M rows / year (bookings 0.55 M + door and Wi-Fi events 4.4 M + credit movements 0.4 M + payments 0.16 M) × ~100–200 bytes per row and its index entries | far below "hundreds of GB" (S10 lab sheet): Postgres alone is likely enough — D5 |
| Freshness | free spaces and credit balance: **exact, real time** · utilisation, revenue, amenity reports: **up to 24 h old** · exchange rates: daily | — | no cache for Q1/Q2; reports may run on a copy — D5 |
| Time zones | 3 zones; times stored as `timestamptz`, reported in the location's local time | Bangkok +7, Singapore +8, Barcelona +1/+2 | Q3, Q5 |
| Retention | bookings, credits, payments: 7 years (accounting) · door and Wi-Fi events: 2 years | assumed | size of the largest table — D5 |

## 6. What must never happen
| Rule | Enforced by |
|---|---|
| **A space is double-booked** (two confirmed bookings of one space overlap) | `EXCLUDE` constraint on (space, time range), which holds for two requests arriving at the same moment |
| **A company's credits go negative** | `CHECK (credit_balance >= 0)`; a trigger moves the balance in the same statement as each credit movement, so a second deduction arriving at the same moment waits on the company row |
| A credit movement is edited or deleted | append-only ledger (a trigger rejects UPDATE and DELETE) |
| A booking is charged twice | one debit, one refund and one card payment per booking (three partial UNIQUE indexes) |
| A booking ends before it starts, or lasts more than 12 hours | `CHECK` |

## 7. Assumptions the team chose
1. **Every desk is its own space** with capacity 1; booking a hot desk means the system picks any free desk.
2. **Company members pay with their company's credits; individual members pay by card** for each booking.
3. **Revenue counts where money is received:** a card payment at the location of the booked space; a plan
   or top-up at the location that sold it. Credits spent at another location do not move revenue.
4. Each location has the same opening hours every day (we use 08:00–20:00 local).
5. Q7 measures room equipment by booked hours. Location-wide amenities (shower, café) have no usage
   signal in the data, so they are listed per location but not ranked.
