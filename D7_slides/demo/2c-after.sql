-- DeskNest live demo, part 2, after: one booking holds the hour, one debit, the balance moved once.
\pset pager off
SELECT booking_id, member_id, starts_at, ends_at, status
FROM booking
WHERE space_id = 3 AND tstzrange(starts_at, ends_at, '[)') && tstzrange('2026-12-18 14:00+07', '2026-12-18 15:00+07', '[)');
SELECT ct.booking_id, ct.kind, ct.delta, c.credit_balance AS company_001_balance_now
FROM credit_transaction ct JOIN company c USING (company_id)
WHERE ct.company_id = 1 AND ct.booking_id IN (
      SELECT booking_id FROM booking WHERE space_id = 3 AND starts_at = '2026-12-18 14:00+07');
