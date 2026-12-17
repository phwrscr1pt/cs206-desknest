# DeskNest — D2 access: who can see and change what

Session 11: *"I want you to enable row level security and also think about accesses and different permissions
for different users"*, and on Friday, *"Who can access and what? What tables, what rows … what should they see,
what should they not see?"* (CS206 `notes/DAY11.md`, Homework and "Friday will ask"). This is our answer.
The SQL is `D2-access.sql`; the tests are `work/access-tests.sql`, recorded in `work/access-tests.out.txt`.

## How it works

- One role per job (session 11's rule), one for each user in D1 §2. The application logs in with its own
  login and uses the role of the screen it serves. It never logs in as the owner, because the tables' owner skips
  row-level security (PostgreSQL manual §5.9).
- Who the request is for is a setting the server writes after login, for one transaction:
  `SET LOCAL app.member_id = '2958'` (or `app.company_id`, `app.location_id`). This is session 11's partner demo,
  where `app.restaurant_id` did the same job.
- GRANT decides tables and columns, and a policy decides rows. For example, a manager is granted
  `member(member_id, company_id, full_name, home_location_id)` but not `email`, and a policy then keeps only the
  members who booked at that manager's location.
- Fail closed. With row-level security on and no policy that applies, a role sees no rows (manual §5.9:
  "default-deny"). A missing login reads as NULL, and NULL matches nothing.

## SQL injection

The other half of session 11: *"Never build SQL from user text."* DeskNest has no application yet, so the habit
is a rule for whoever writes one. Every value a user types goes in as a parameter, never glued into the string.
Booking goes through `book_space()`, which takes its arguments as parameters, so a booking screen has nothing
left to glue. The roles above are what stops the damage if someone writes the query the wrong way anyway: a
member's login cannot read another company's rows even when the query asks for all of them, because the policy
filters first.

## The roles

| Role | Used for | Sees | May change | Refused |
|---|---|---|---|---|
| `desknest_member` | a member in the app (`app.member_id`) | own bookings and own member row; every space, amenity and location; `space_busy` (when each space is taken, not by whom) | book through `book_space()`; cancel own future booking | writing a booking or a ledger row directly; other members' rows; payments; door events |
| `desknest_company_admin` | a company's admin (`app.company_id`) | own company: balance, plans, ledger, payments, staff | nothing (read only) | top-ups and balance changes; bookings |
| `desknest_manager` | one location's manager (`app.location_id`) | that location's bookings and door events; names (not emails) of members who booked there | that location's spaces, prices, amenities and equipment | other locations; emails; money |
| `desknest_finance` | finance reports | all payments, rates, bookings, companies and ledger | nothing (read only) | the member table; any write |
| `desknest_door` | door and Wi-Fi system | nothing | insert an event | reading any table, even with `INSERT … RETURNING` |
| owner | whoever runs `D2-schema.sql` and migrations | everything; skips row-level security | everything | the application must never log in as it |

The 8 questions by role: Q1 member (through `space_busy`) and manager · Q2 and Q6 company admin (own company)
and finance (all) · Q3, Q4, Q7 and Q8 manager (own location) · Q5 finance.

Personal data, marked with `COMMENT ON` in the database: `member.email` and `member.full_name`, `booking` (who
was where, and when), and `access_event` (every entry a member made).

## Three choices to be able to defend

1. `space_busy` is a view, so members can search for free rooms without seeing other people's bookings. A
   plain view reads its tables with the view owner's rights (CREATE VIEW, `security_invoker` off by default), and
   the owner skips row-level security. A member therefore sees every confirmed booking's space and times there,
   41,889 rows, while `booking` itself still shows them their own 28.
2. Booking goes through `book_space()`, not INSERT. It is D4's statement in a `SECURITY DEFINER` function, so a
   member can book without holding INSERT on `booking` or `credit_transaction`. A member who could insert ledger
   rows could write themselves a top-up. The price comes from the space row, never from the request (session 11's
   clinic team: "not trusting anything that is sent from the client"). The function skips row-level security
   because it runs as its owner. That is why it takes the member from the login setting, never from an argument,
   and pins `search_path` (CREATE FUNCTION, "Writing SECURITY DEFINER Functions Safely"). The EXCLUDE constraint and
   the balance CHECK still hold inside it (tests B12, B13).
3. Whoever benefits from credits cannot create them. No role here may insert a ledger row or a payment, or
   update a balance. Top-ups are written by the payment service once a card clears. That matches D2-normal-form.md:
   "the application role will not be granted UPDATE on `credit_balance`". A member's cancel does write one ledger row,
   the refund, but through the trigger `booking_cancel_refund` (D2-schema.sql), never directly: it is the booking's own
   debit reversed, at most once per booking, so it gives back what was taken and never more (B17).

## Tested

`work/access-tests.sql` gives **45 PASS** on PostgreSQL 17.12 with the D3 seed (44 until 16 Dec; B17 is the refund). Each test runs in a transaction
that is rolled back. Every expected count is taken first as the owner, and each refusal is checked against its
exact error class. Examples:

- the same query as manager of location 1 returns 15,262 bookings, and as manager of location 2 returns 15,399;
- member 985 cancelling member 2958's booking changes 0 rows;
- a manager inserting a space at another location gets *new row violates row-level security policy*.

After `D2-access.sql`, D3's `checks.sql` and `queries.sql` print exactly what their `.out.txt` files record. They
run as the owner.

## Limits we know

- The database trusts the server. Whoever holds the application's login can set any `app.member_id` and use
  any of these roles; `work/ai-pair-s11/4-reattack.out.txt` test c shows it. Real isolation needs an identity the
  caller cannot invent: a database login per user, or a signed token verified before its claims reach the
  database, with the signing key out of the callers' reach. In Supabase, PostgREST verifies the JWT and
  `auth.uid()` only reads its claims; it does not check the signature itself.
- Cancelling refunds in full, whenever it happens. Since 16 Dec the trigger `booking_cancel_refund` writes the
  refund in the same statement as the cancel (B17). A member can only cancel before the booking starts (the policy),
  but there is no "no refund within 24 hours" rule: the seed and Q6 assume a full refund, and we kept that. It has to
  be `SECURITY DEFINER`: as an ordinary trigger, the member's cancel fails with "permission denied for table
  credit_transaction" (tried on 16 Dec).
- Some occupancy is visible. `space_busy` shows past occupancy as well, which is business data even though it
  is not personal. A clash error from EXCLUDE shows the time range of the booking it clashes with, but not who made
  that booking.
- The door system may write an event for any location, because nothing identifies one door controller from another.

## Sources

PostgreSQL 17.12 manual through the course canon (NotebookLM M06-Databases, sources S20 and S24), asked on 2026-12-16;
the answer, with quotes, is in `work/access-grounding/2026-12-16-q01-rls-semantics.json`. Used: §5.8 privileges,
column grants, sequences; §5.9 default-deny and the owner bypass; CREATE POLICY (USING vs WITH CHECK, permissive
policies are combined with OR); CREATE VIEW (`security_invoker`); CREATE FUNCTION (SECURITY DEFINER); GRANT (a table
grant does not cover its sequence). Checked by running them, not taken from the manual: a setting reads `''` after
its transaction ends; new functions are executable by PUBLIC; ordinary roles cannot CREATE in `public`.
