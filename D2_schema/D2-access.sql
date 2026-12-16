-- DeskNest — D2 access: roles, grants and row-level security (CS206 final project, Case 7) · Team: Leo, Fay
-- Runs after D2-schema.sql, before or after the seed (it changes no data):
--   psql -v ON_ERROR_STOP=1 -f D2_schema/D2-schema.sql -f D2_schema/D2-access.sql
-- Tests: work/access-tests.sql (recorded run: work/access-tests.out.txt). The reasons: D2-access.md.
--
-- The pattern is session 11's: one role per job, not one login for everyone, and row-level security
-- as "a WHERE clause the database adds for you". GRANT decides which tables and columns a role may
-- touch; a policy decides which rows inside them it sees.
--
-- Who a request is for arrives as a setting the server writes after login, for one transaction:
--     SET LOCAL app.member_id = '2958';      -- or app.company_id, app.location_id
-- as app.restaurant_id did in the session 11 partner demo. Not set means no rows (fail closed).
--
-- The tables' owner (whoever runs D2-schema.sql) skips row-level security (PostgreSQL manual §5.9),
-- so the application never connects as the owner. D3's scripts do run as the owner, so nothing in
-- this file changes their results.

-- =====================================================================  one role per job
-- Group roles with no password. The application's login is granted the role for the screen it is
-- serving (GRANT desknest_member TO web_app), never the owner.
DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['desknest_member',          -- a member using the app: book, cancel, see their own
                           'desknest_company_admin',   -- a company's admin: balance, ledger, their staff
                           'desknest_manager',         -- a location manager: one location's spaces and bookings
                           'desknest_finance',         -- finance: money in every location, no personal data
                           'desknest_door'] LOOP       -- the door and Wi-Fi system: writes events, reads nothing
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN   -- roles belong to the server, not the database
      EXECUTE format('CREATE ROLE %I NOLOGIN', r);
    END IF;
  END LOOP;
END $$;

-- Who the request is for. NULL when the server set nothing, and also when it set a value in an
-- earlier transaction: after that transaction ends the setting reads '' (tested), and ''::int would
-- be an error. NULL matches no row, so a forgotten login sees nothing instead of everything.
CREATE FUNCTION app_member_id()   RETURNS int LANGUAGE sql STABLE
  AS $$ SELECT nullif(current_setting('app.member_id',   true), '')::int $$;
CREATE FUNCTION app_company_id()  RETURNS int LANGUAGE sql STABLE
  AS $$ SELECT nullif(current_setting('app.company_id',  true), '')::int $$;
CREATE FUNCTION app_location_id() RETURNS int LANGUAGE sql STABLE
  AS $$ SELECT nullif(current_setting('app.location_id', true), '')::int $$;

-- =====================================================================  personal data, marked
COMMENT ON COLUMN member.email     IS 'Personal data. Read by the member and their company admin; not by managers or finance.';
COMMENT ON COLUMN member.full_name IS 'Personal data. Read by the member, their company admin, and managers of locations they booked.';
COMMENT ON TABLE  booking          IS 'Personal data: who was where, when. Rows by role: own (member), one location (manager), all (finance).';
COMMENT ON TABLE  access_event     IS 'Personal data: every entry a member made. Written by the door system, read by that location''s manager only.';

-- =====================================================================  places and the twist
-- What exists and what it offers is public to every signed-in role.
GRANT SELECT ON currency, location, amenity, space, location_amenity, space_amenity
  TO desknest_member, desknest_company_admin, desknest_manager, desknest_finance;
GRANT SELECT ON exchange_rate TO desknest_finance;

-- A manager runs one location's spaces, amenities and equipment (D1 §2), and only that one.
-- No DELETE on space: bookings point at it, so a space is retired with is_active = false.
GRANT INSERT, UPDATE (name, capacity, credits_per_hour, price_per_hour, is_active) ON space TO desknest_manager;
GRANT USAGE ON SEQUENCE space_space_id_seq TO desknest_manager;   -- a table grant does not cover its sequence
GRANT INSERT, DELETE ON location_amenity TO desknest_manager;
GRANT INSERT, UPDATE (quantity), DELETE ON space_amenity TO desknest_manager;

ALTER TABLE space            ENABLE ROW LEVEL SECURITY;
ALTER TABLE location_amenity ENABLE ROW LEVEL SECURITY;
ALTER TABLE space_amenity    ENABLE ROW LEVEL SECURITY;

-- Once row-level security is on, a role with no policy sees no rows ("default deny"), so reading
-- needs a policy of its own even where everyone may read everything.
CREATE POLICY space_read ON space FOR SELECT
  TO desknest_member, desknest_company_admin, desknest_manager, desknest_finance USING (true);
CREATE POLICY space_manager_insert ON space FOR INSERT TO desknest_manager
  WITH CHECK (location_id = app_location_id());
CREATE POLICY space_manager_update ON space FOR UPDATE TO desknest_manager
  USING (location_id = app_location_id()) WITH CHECK (location_id = app_location_id());

CREATE POLICY location_amenity_read ON location_amenity FOR SELECT
  TO desknest_member, desknest_company_admin, desknest_manager, desknest_finance USING (true);
CREATE POLICY location_amenity_manager ON location_amenity FOR ALL TO desknest_manager
  USING (location_id = app_location_id()) WITH CHECK (location_id = app_location_id());

CREATE POLICY space_amenity_read ON space_amenity FOR SELECT
  TO desknest_member, desknest_company_admin, desknest_manager, desknest_finance USING (true);
CREATE POLICY space_amenity_manager ON space_amenity FOR ALL TO desknest_manager
  USING      (space_id IN (SELECT space_id FROM space WHERE location_id = app_location_id()))
  WITH CHECK (space_id IN (SELECT space_id FROM space WHERE location_id = app_location_id()));

-- =====================================================================  companies and members
ALTER TABLE company   ENABLE ROW LEVEL SECURITY;
ALTER TABLE team_plan ENABLE ROW LEVEL SECURITY;
ALTER TABLE member    ENABLE ROW LEVEL SECURITY;

-- Nobody here gets UPDATE on company: the balance moves only through a ledger row and its trigger
-- (D2-normal-form.md, "What the schema does not stop").
GRANT SELECT ON company, team_plan TO desknest_company_admin, desknest_finance;
CREATE POLICY company_own     ON company   FOR SELECT TO desknest_company_admin USING (company_id = app_company_id());
CREATE POLICY company_all     ON company   FOR SELECT TO desknest_finance       USING (true);
CREATE POLICY team_plan_own   ON team_plan FOR SELECT TO desknest_company_admin USING (company_id = app_company_id());
CREATE POLICY team_plan_all   ON team_plan FOR SELECT TO desknest_finance       USING (true);

-- Columns by GRANT, rows by policy. A manager gets the name but not the email, and only for members
-- who booked at their location: Q4 has to say who did not come in. Finance gets no grant on member at
-- all, so it gets an error, not an empty result.
GRANT SELECT ON member TO desknest_member, desknest_company_admin;
GRANT SELECT (member_id, company_id, full_name, home_location_id) ON member TO desknest_manager;
CREATE POLICY member_self    ON member FOR SELECT TO desknest_member        USING (member_id = app_member_id());
CREATE POLICY member_company ON member FOR SELECT TO desknest_company_admin USING (company_id = app_company_id());
CREATE POLICY member_booked_here ON member FOR SELECT TO desknest_manager
  USING (EXISTS (SELECT 1 FROM booking b JOIN space s ON s.space_id = b.space_id
                 WHERE b.member_id = member.member_id AND s.location_id = app_location_id()));

-- =====================================================================  bookings
ALTER TABLE booking ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON booking TO desknest_member, desknest_manager, desknest_finance;
GRANT UPDATE (status) ON booking TO desknest_member;   -- a member may cancel; times and space stay as booked
-- No INSERT for anyone: a booking is made by book_space() below, which charges for it in the same statement.

CREATE POLICY booking_own ON booking FOR SELECT TO desknest_member
  USING (member_id = app_member_id());
-- Only their own, only a live one, only before it starts, and only to 'cancelled'.
CREATE POLICY booking_own_cancel ON booking FOR UPDATE TO desknest_member
  USING      (member_id = app_member_id() AND status = 'confirmed' AND starts_at > now())
  WITH CHECK (member_id = app_member_id() AND status = 'cancelled');
CREATE POLICY booking_location ON booking FOR SELECT TO desknest_manager
  USING (space_id IN (SELECT space_id FROM space WHERE location_id = app_location_id()));
CREATE POLICY booking_all ON booking FOR SELECT TO desknest_finance
  USING (true);

-- Q1 for a member: when each space is taken, and nothing about who took it. A plain view reads its
-- tables with the view owner's rights unless it is created with security_invoker (CREATE VIEW), and
-- the owner skips row-level security, so here a member sees every confirmed booking's space and times,
-- while the booking table still shows them only their own.
CREATE VIEW space_busy AS
  SELECT space_id, starts_at, ends_at FROM booking WHERE status = 'confirmed';
GRANT SELECT ON space_busy TO desknest_member;

-- =====================================================================  credits and money
ALTER TABLE credit_transaction ENABLE ROW LEVEL SECURITY;
ALTER TABLE payment            ENABLE ROW LEVEL SECURITY;

-- Read only, for both roles. Credits are written by book_space() (a debit) and by the payment
-- service after a card clears (plan grants and top-ups), never by the person who benefits from them.
GRANT SELECT ON credit_transaction, payment TO desknest_company_admin, desknest_finance;
CREATE POLICY credit_tx_own ON credit_transaction FOR SELECT TO desknest_company_admin USING (company_id = app_company_id());
CREATE POLICY credit_tx_all ON credit_transaction FOR SELECT TO desknest_finance       USING (true);
CREATE POLICY payment_own   ON payment            FOR SELECT TO desknest_company_admin USING (company_id = app_company_id());
CREATE POLICY payment_all   ON payment            FOR SELECT TO desknest_finance       USING (true);

-- =====================================================================  doors and Wi-Fi
ALTER TABLE access_event ENABLE ROW LEVEL SECURITY;

-- The door system writes and cannot read back; INSERT ... RETURNING would need SELECT, which it lacks.
GRANT INSERT ON access_event TO desknest_door;
GRANT USAGE ON SEQUENCE access_event_access_event_id_seq TO desknest_door;
CREATE POLICY access_event_door ON access_event FOR INSERT TO desknest_door WITH CHECK (true);

GRANT SELECT ON access_event TO desknest_manager;
CREATE POLICY access_event_location ON access_event FOR SELECT TO desknest_manager
  USING (location_id = app_location_id());

-- =====================================================================  the critical write, for a member
-- D4's statement, wrapped so a member can run it without being able to write bookings or ledger rows
-- directly. It runs as its owner (SECURITY DEFINER), and the owner skips row-level security, so:
--   * the member comes from the login setting, never from an argument;
--   * the price comes from the space row, never from the request;
--   * search_path is pinned to trusted schemas with pg_temp last (CREATE FUNCTION, "Writing SECURITY
--     DEFINER Functions Safely"). public is trusted because since PostgreSQL 15 ordinary roles may not
--     CREATE in it (here has_schema_privilege('public', 'public', 'CREATE') is false). It has to be on
--     the path: the ledger trigger this insert fires names company without a schema.
-- The EXCLUDE constraint and the balance CHECK still apply: constraints do not depend on who writes.
CREATE FUNCTION book_space(p_space_id int, p_starts_at timestamptz, p_ends_at timestamptz)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  v_member  int := nullif(current_setting('app.member_id', true), '')::int;
  v_booking bigint;
BEGIN
  IF v_member IS NULL THEN
    RAISE EXCEPTION 'book_space: no member is logged in' USING ERRCODE = 'insufficient_privilege';
  END IF;

  WITH new_booking AS (
      INSERT INTO public.booking (space_id, member_id, starts_at, ends_at)
      VALUES (p_space_id, v_member, p_starts_at, p_ends_at)
      RETURNING booking_id, space_id, member_id, starts_at, ends_at
  ), debit AS (
      INSERT INTO public.credit_transaction (company_id, booking_id, kind, delta)
      SELECT m.company_id, nb.booking_id, 'booking',
             -(sp.credits_per_hour * extract(epoch FROM nb.ends_at - nb.starts_at) / 3600)::int
      FROM new_booking nb
      JOIN public.member m  ON m.member_id = nb.member_id
      JOIN public.space  sp ON sp.space_id = nb.space_id
      WHERE m.company_id IS NOT NULL            -- an individual member pays by card: no debit
  )
  SELECT booking_id INTO v_booking FROM new_booking;   -- a data-modifying WITH runs whether or not it is read
  RETURN v_booking;
END $$;

REVOKE ALL ON FUNCTION book_space(int, timestamptz, timestamptz) FROM PUBLIC;   -- functions are executable by everyone by default
GRANT EXECUTE ON FUNCTION book_space(int, timestamptz, timestamptz) TO desknest_member;
