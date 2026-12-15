-- Attempt 2, after attacking attempt 1 on the seed. Three changes:
--   1. look at the existing rows BEFORE adding anything, because a trigger checks none of them
--   2. guard the other side too: the rule spans booking, space and location, and attempt 1 watched
--      only booking, so one UPDATE on location broke 6,084 rows in silence
--   3. split it, because on 1,000,000 rows the scan cannot sit inside the deploy

-- ===== deploy 1, expand: guard every new and changed row. Nothing is rewritten.
BEGIN;

CREATE OR REPLACE FUNCTION booking_inside_opening_hours() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE tz text; o time; c time;
BEGIN
    SELECT l.timezone, l.opens_at, l.closes_at INTO tz, o, c
    FROM space s JOIN location l USING (location_id)
    WHERE s.space_id = NEW.space_id;

    IF (NEW.starts_at AT TIME ZONE tz)::time < o
    OR (NEW.ends_at   AT TIME ZONE tz)::time > c THEN
        RAISE EXCEPTION 'booking is outside the opening hours of its location (% to % %)', o, c, tz;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS booking_inside_opening_hours ON booking;
CREATE TRIGGER booking_inside_opening_hours
    BEFORE INSERT OR UPDATE OF space_id, starts_at, ends_at ON booking
    FOR EACH ROW EXECUTE FUNCTION booking_inside_opening_hours();

-- The other side. Shortening a location's day, or moving a space to another location, breaks the
-- same rule from a table the booking trigger never sees.
CREATE OR REPLACE FUNCTION location_hours_keep_bookings_valid() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE bad int;
BEGIN
    SELECT count(*) INTO bad
    FROM booking b JOIN space s USING (space_id)
    WHERE s.location_id = NEW.location_id
      AND b.status = 'confirmed'
      AND ((b.starts_at AT TIME ZONE NEW.timezone)::time < NEW.opens_at
        OR (b.ends_at   AT TIME ZONE NEW.timezone)::time > NEW.closes_at);

    IF bad > 0 THEN
        RAISE EXCEPTION '% confirmed bookings would fall outside the new opening hours', bad;
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS location_hours_keep_bookings_valid ON location;
CREATE TRIGGER location_hours_keep_bookings_valid
    BEFORE UPDATE OF opens_at, closes_at, timezone ON location
    FOR EACH ROW EXECUTE FUNCTION location_hours_keep_bookings_valid();

COMMIT;
