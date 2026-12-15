-- Attempt 1, written cold from the prompt in 1-prompt.txt.
BEGIN;

CREATE FUNCTION booking_inside_opening_hours() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE tz text; o time; c time;
BEGIN
    SELECT l.timezone, l.opens_at, l.closes_at INTO tz, o, c
    FROM space s JOIN location l USING (location_id)
    WHERE s.space_id = NEW.space_id;

    IF (NEW.starts_at AT TIME ZONE tz)::time < o
    OR (NEW.ends_at   AT TIME ZONE tz)::time > c THEN
        RAISE EXCEPTION 'booking % is outside the opening hours of its location', NEW.booking_id;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER booking_inside_opening_hours
    BEFORE INSERT OR UPDATE ON booking
    FOR EACH ROW EXECUTE FUNCTION booking_inside_opening_hours();

COMMIT;
