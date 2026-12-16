# DeskNest (PostgreSQL 17) — revised claims after a first correctness review. Check only these.

R3. Two concurrent single-row inserts of overlapping bookings can deadlock (each inserts its index entry, then checks
    for conflicts, and waits on the other's uncommitted entry). PostgreSQL aborts one transaction with SQLSTATE 40P01.
    The application retries the whole transaction; the retry may then fail with 23P01 because the other booking
    committed, which is the correct outcome.
R7. With RLS enabled on a table, a role subject to RLS sees and changes no rows unless a policy allows it. The table
    owner is not subject to RLS unless the table has FORCE ROW LEVEL SECURITY; superusers and BYPASSRLS roles always
    bypass RLS, with or without FORCE.
R9. book_space() (SECURITY DEFINER, owned by the table owner, so RLS does not restrict it) takes the member id from
    current_setting('app.member_id'), which the application server sets after it has authenticated the user, rather
    than from a function argument taken from the request. That is not an authenticated identity: anyone who connects
    directly with the member role can SET app.member_id to any value, so the protection holds only while only the
    trusted application server connects. A real system would use an identity the server cannot forge, such as a signed
    token checked in the database (Supabase's auth.uid()).
R11. company.credit_balance, the sum of that company's ledger rows, is stored derived data: a deliberate redundancy
    (denormalisation) kept equal to the ledger by a trigger in the same transaction. It is not a 3NF violation,
    because company_id -> credit_balance is a dependency on the key. The schema's actual departure from 3NF is
    location.currency_code, which is determined by location.country_code (a non-key attribute): a transitive
    dependency the team tolerates (three locations, and currency_code is still a foreign key to currency).
R13. ACID. Atomicity: all of a transaction's changes happen or none do. Consistency: a transaction takes the database
    from a state that satisfies its constraints and invariants to another such state. Isolation: concurrent
    transactions do not interfere; the strongest level, SERIALIZABLE, gives a result equivalent to running them one
    at a time in some order, while PostgreSQL's default READ COMMITTED prevents dirty reads but allows non-repeatable
    reads and phantoms. Durability: once COMMIT returns, the change survives a crash (with the default durable
    settings, fsync and synchronous_commit on).
R14. Point-in-time recovery = a base backup plus an unbroken sequence of archived WAL. It restores the whole cluster to
    a chosen moment after the base backup finished, as far as the archived WAL reaches. Every committed transaction is
    either entirely in or entirely out of the restored state, so a booking and its credit debit (one transaction)
    come back together, and credit_balance equals its ledger after the restore if it did at that moment. A pg_dump
    restore loses everything after the dump's snapshot.
R15. Choosing an RPO of 1 minute is a business decision about how much recent work may be lost. It is not required by
    the balance-equals-ledger invariant, since any PITR target is transaction-consistent.
