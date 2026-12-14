-- Fix: the database itself decides whose rows a request may touch (row-level security).
-- Identity arrives per transaction as app.member_id, set by the server after login.
BEGIN;
UPDATE booking SET status = 'confirmed' WHERE booking_id = 9002;   -- undo the attack

ALTER TABLE booking ENABLE ROW LEVEL SECURITY;

CREATE POLICY booking_own_select ON booking FOR SELECT TO desknest_web
    USING (member_id = current_setting('app.member_id', true)::int);

CREATE POLICY booking_own_cancel ON booking FOR UPDATE TO desknest_web
    USING      (member_id = current_setting('app.member_id', true)::int)
    WITH CHECK (member_id = current_setting('app.member_id', true)::int);

GRANT SELECT ON booking, space, location TO desknest_web;
GRANT UPDATE (status) ON booking TO desknest_web;

-- The functions no longer take a member id, and run as the CALLER (SECURITY INVOKER),
-- so RLS applies inside them. SECURITY DEFINER ran them as the table owner, who skips RLS.
DROP FUNCTION desknest_api.my_bookings(integer, text);
DROP FUNCTION desknest_api.cancel_my_booking(integer, bigint);

CREATE FUNCTION desknest_api.my_bookings(p_location_name text)
RETURNS TABLE (booking_id bigint, space_name text, location_name text,
               starts_local timestamp, ends_local timestamp, location_timezone text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = pg_catalog, pg_temp
AS $$
    SELECT b.booking_id, s.name, l.name,
           b.starts_at AT TIME ZONE l.timezone, b.ends_at AT TIME ZONE l.timezone, l.timezone
    FROM public.booking b
    JOIN public.space s    ON s.space_id = b.space_id
    JOIN public.location l ON l.location_id = s.location_id
    WHERE b.status = 'confirmed' AND b.starts_at > statement_timestamp()
      AND (p_location_name IS NULL OR l.name = p_location_name)      -- no member filter: RLS does it
    ORDER BY b.starts_at, b.booking_id;
$$;

CREATE FUNCTION desknest_api.cancel_my_booking(p_booking_id bigint)
RETURNS boolean
LANGUAGE sql SECURITY INVOKER SET search_path = pg_catalog, pg_temp
AS $$
    WITH cancelled AS (
        UPDATE public.booking b SET status = 'cancelled'
        WHERE b.booking_id = p_booking_id AND b.status = 'confirmed'
          AND b.starts_at > statement_timestamp()
        RETURNING b.booking_id)
    SELECT EXISTS (SELECT 1 FROM cancelled);
$$;

REVOKE ALL ON FUNCTION desknest_api.my_bookings(text), desknest_api.cancel_my_booking(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION desknest_api.my_bookings(text), desknest_api.cancel_my_booking(bigint) TO desknest_web;
COMMIT;
