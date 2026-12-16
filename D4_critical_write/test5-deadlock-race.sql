-- Test 5. Can two plain single-booking writes deadlock, with no multi-room transaction?
-- Test 4 showed a deadlock between two transactions that each booked two rooms. This asks the
-- narrower question, because D4-critical-write.md first claimed the answer was no and it is yes.
--
-- Postgres writes the index entry for a new booking and THEN runs the exclusion check. So if two
-- sessions both write their entry before either checks, each finds the other's and waits for it,
-- and that is a cycle. It needs them to collide inside that window, so it is a race rather than
-- something pg_sleep can stage, which is why this test hammers instead of interleaving by hand.
--
-- try_book returns the outcome instead of raising, so the load generator is not stopped by the
-- overlap errors that are the expected result most of the time.
--
-- The 30 slots run round the clock (01:00 to 07:30 the next day), so D2's opening-hours trigger
-- (added 16 Dec) would refuse most of them before they could collide. This test is about the
-- EXCLUDE race, not opening hours, so the trigger is off here, in the throwaway d4 database only.
-- Tests 1 to 4 keep it on. With it off, the test runs exactly as it was recorded on 15 Dec.
ALTER TABLE booking DISABLE TRIGGER booking_fits_its_space;

CREATE OR REPLACE FUNCTION try_book(p_slot int) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO booking (space_id, member_id, starts_at, ends_at)
    VALUES (1, 1, timestamptz '2029-01-01 00:00+07' + (p_slot * interval '1 hour'),
                  timestamptz '2029-01-01 00:00+07' + (p_slot * interval '1 hour') + interval '90 minutes');
    RETURN 'ok';
EXCEPTION
    WHEN deadlock_detected   THEN RETURN 'DEADLOCK';
    WHEN exclusion_violation THEN RETURN 'overlap';
END $$;
