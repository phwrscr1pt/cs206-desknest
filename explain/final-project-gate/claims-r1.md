# DeskNest (CS206 final project, PostgreSQL 17) — claims a study page will teach, to be repeated at an oral defence

Context: a co-working booking database. Tables include booking(space_id, member_id, starts_at timestamptz,
ends_at timestamptz, status 'confirmed'|'cancelled'), company(credit_balance int CHECK (credit_balance >= 0)),
credit_transaction (append-only ledger; kind booking/refund/plan_grant/top_up/adjustment; delta),
location(timezone text, opens_at time, closes_at time, CHECK (closes_at > opens_at)), space(is_active bool).
A trigger credit_tx_apply (AFTER INSERT ON credit_transaction) does UPDATE company SET credit_balance = credit_balance + NEW.delta.

C1. `EXCLUDE USING gist (space_id WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&) WHERE (status = 'confirmed')`
    guarantees no two confirmed bookings of the same space have overlapping time ranges. The btree_gist extension is
    needed so a GiST index can handle `=` on an integer column. `'[)'` (start included, end excluded) means 10:00-11:00
    and 11:00-12:00 do not overlap. Cancelled bookings are ignored because of the WHERE (a partial constraint).
C2. If session A has inserted a booking but not committed, and session B inserts a conflicting booking, B waits for
    A's transaction. If A commits, B fails with an exclusion violation (SQLSTATE 23P01). If A rolls back, B succeeds.
C3. Two concurrent single-row inserts of overlapping bookings can deadlock: PostgreSQL inserts the new index entry
    first and then checks for conflicts, so each session can find the other's uncommitted entry and wait for the
    other's transaction. PostgreSQL detects the cycle (after deadlock_timeout, 1 s by default) and aborts one with
    SQLSTATE 40P01; the application should retry it. (The team measured 29 deadlocks in 5,311 attempts with pgbench.)
C4. A CHECK constraint can only use the columns of the row being checked. A rule that needs another table's row
    (opening hours live on location, the booking is in booking) cannot be a CHECK; it needs a trigger.
C5. An AFTER ROW trigger runs after the row's own CHECK constraints and the (non-deferred) exclusion constraint have
    accepted it, so a row that breaks those is reported by them first. Raising an exception in the AFTER trigger
    aborts the whole statement: if the booking INSERT is inside a data-modifying WITH that also inserts the credit
    debit, the debit is undone too.
C6. A function declared SECURITY DEFINER runs with the privileges of the role that owns it. So a trigger function
    owned by the table owner and declared SECURITY DEFINER can insert a refund row into credit_transaction even when
    the role whose UPDATE fired the trigger has no INSERT privilege on credit_transaction. As an ordinary (SECURITY
    INVOKER) trigger function, that UPDATE fails with "permission denied for table credit_transaction".
    SECURITY DEFINER functions should pin search_path (for example `SET search_path = public, pg_temp`).
C7. After `ALTER TABLE ... ENABLE ROW LEVEL SECURITY`, a role subject to RLS sees and changes no rows unless a policy
    allows it (default deny). The table's owner, superusers and BYPASSRLS roles are not subject to RLS unless the
    table also has FORCE ROW LEVEL SECURITY. In a policy, USING decides which existing rows are visible or can be
    updated; WITH CHECK decides which new or changed row values are allowed.
C8. A plain view (security_invoker off, the default) reads its base tables with the view owner's privileges; if the
    view's owner owns the tables, row-level security on them is bypassed through the view.
C9. A SECURITY DEFINER function owned by the tables' owner also bypasses those tables' RLS. That is why the booking
    function takes the member id from a session setting (current_setting('app.member_id')), never from an argument.
C10. `UNIQUE (name)` on a text column compares exact strings, so 'projector' and 'Projector' can both be inserted.
    `CREATE UNIQUE INDEX ... ON amenity (lower(name))` refuses the second spelling.
C11. The schema is in third normal form except one deliberate exception: company.credit_balance is derived data (the
    sum of that company's credit_transaction.delta). It is kept because the overdraft rule must be a CHECK on one row,
    and a trigger keeps it equal to the ledger in the same transaction. The team calls this "the one place we broke
    3NF on purpose".
C12. READ COMMITTED is PostgreSQL's default isolation level. A lost update happens when two transactions read a value
    and both write back a result computed from what they read. Doing it in one statement,
    `UPDATE company SET credit_balance = credit_balance + delta`, avoids it: the second UPDATE waits for the first's
    row lock and then applies its change to the newly committed value.
C13. ACID: atomicity = all of a transaction's statements happen or none; consistency = the constraints still hold when
    it ends; isolation = a concurrent transaction does not see another's uncommitted work; durability = once committed,
    a crash cannot undo it.
C14. RPO = the most data, measured in time, the business accepts losing; RTO = the longest it accepts being down.
    pg_dump gives an RPO of "since the last dump". Point-in-time recovery = a base backup plus the archived WAL, and
    can restore to any moment after the base backup. Because every table is in one database, one PITR brings them all
    back to the same instant, so credit_balance still equals its ledger after a restore.
C15. With `CREATE INDEX ... ON booking (space_id, starts_at) INCLUDE (ends_at) WHERE status = 'confirmed'`, a query
    that needs only those columns for confirmed rows can use an Index Only Scan; "Heap Fetches: 0" means it did not
    visit the table, which needs the visibility map to mark the pages all-visible (for example after VACUUM).
C16. The GiST index that the EXCLUDE constraint creates can also serve an overlap search (`&&`) such as "which rooms
    are free from 10:00 to 12:00", so that query needs no index of its own.
C17. Plain `CREATE INDEX` blocks writes to the table while it builds; `CREATE INDEX CONCURRENTLY` does not, at the cost
    of a slower build and not running inside a transaction block.
C18. A trigger declared `AFTER UPDATE OF status ON booking FOR EACH ROW WHEN (OLD.status = 'confirmed' AND
    NEW.status = 'cancelled')` fires only on that transition. With a partial UNIQUE index on
    credit_transaction(booking_id) WHERE kind = 'refund' and a NOT EXISTS check, a booking gets at most one refund.
C19. A booking is inside its location's opening hours exactly when, with local = `timestamptz AT TIME ZONE
    location.timezone`: the local start date equals the local end date, the local start time >= opens_at, and the
    local end time <= closes_at (given closes_at < 24:00). Checking only the two times lets 19:00 -> 07:00 the next
    day through, since 19:00 >= 08:00 and 07:00 <= 20:00.
C20. Revenue in more than one currency: store the amount in the currency the customer paid plus the currency code, and
    convert to USD only when reporting (with a dated exchange rate), rather than storing only a converted USD amount.
