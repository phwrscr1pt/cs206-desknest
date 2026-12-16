-- DeskNest — D2 schema (CS206 final project, Case 7) · Team: Leo, Fay
-- Runs on an empty PostgreSQL 17 database:   psql -v ON_ERROR_STOP=1 -f D2-schema.sql
--
-- The business rules this file enforces (D1 §6):
--   * a space is never double-booked            -> EXCLUDE constraint booking_no_overlap
--   * company credits never go negative         -> CHECK (credit_balance >= 0) on company,
--                                                  balance kept = SUM(ledger) by trigger credit_tx_apply
--   * cancelling gives the credits back         -> trigger booking_cancel_refund, a full refund
--   * amenities differ by location (the twist)  -> location_amenity and space_amenity
--   * a booking lies inside its location's      -> trigger booking_fits_its_space, and
--     opening hours, on an active space            location_hours_keep_bookings for the other side
--   * every row is well-formed                  -> PK, FK, NOT NULL, UNIQUE and CHECK below
-- No indexes for the 8 questions yet: D3 measures them before and after (EXPLAIN ANALYZE).
-- The only indexes here are the ones keys and constraints create, plus four UNIQUE indexes that are
-- business rules: one debit, one refund and one card payment per booking (partial), and one spelling
-- of each amenity whatever its case (on lower(name)).

CREATE EXTENSION IF NOT EXISTS btree_gist;   -- lets one EXCLUDE constraint mix "=" (int) and "&&" (range)

-- =====================================================================  places
CREATE TABLE currency (
    currency_code  char(3)  PRIMARY KEY,                      -- ISO 4217: THB, SGD, EUR, USD
    name           text     NOT NULL
);

CREATE TABLE location (
    location_id    serial   PRIMARY KEY,
    name           text     NOT NULL UNIQUE,
    city           text     NOT NULL,
    country_code   char(2)  NOT NULL,                         -- ISO 3166: TH, SG, ES
    currency_code  char(3)  NOT NULL REFERENCES currency (currency_code),
    timezone       text     NOT NULL,                         -- IANA: Asia/Bangkok, Asia/Singapore, Europe/Madrid
    opens_at       time     NOT NULL,                         -- local time, the same every day
    closes_at      time     NOT NULL,
    CHECK (closes_at > opens_at)
);

CREATE TABLE space (
    space_id          serial         PRIMARY KEY,
    location_id       int            NOT NULL REFERENCES location (location_id),
    name              text           NOT NULL,
    space_type        text           NOT NULL CHECK (space_type IN ('hot_desk', 'fixed_desk', 'meeting_room')),
    capacity          int            NOT NULL CHECK (capacity > 0),            -- people; a desk is 1
    credits_per_hour  int            NOT NULL CHECK (credits_per_hour > 0),
    price_per_hour    numeric(10,2)  NOT NULL CHECK (price_per_hour > 0),      -- in the location's currency
    is_active         boolean        NOT NULL DEFAULT true,
    UNIQUE (location_id, name),
    UNIQUE (space_id, location_id),                                            -- target of access_event's composite FK
    CHECK (space_type = 'meeting_room' OR capacity = 1)                        -- a desk seats one person
);

-- =====================================================================  the twist: amenities
CREATE TABLE amenity (
    amenity_id  serial  PRIMARY KEY,
    name        text    NOT NULL UNIQUE                       -- 'shower', 'phone booth', 'projector', 'video kit'
);
-- UNIQUE (name) compares exact text, so 'projector' and 'Projector' both passed it, and Q7 would count
-- them as two amenities (ADR-2 in D5). One catalog entry per name, whatever its case:
CREATE UNIQUE INDEX amenity_name_ci ON amenity (lower(name));

CREATE TABLE location_amenity (                               -- what a location offers
    location_id  int  NOT NULL REFERENCES location (location_id),
    amenity_id   int  NOT NULL REFERENCES amenity (amenity_id),
    PRIMARY KEY (location_id, amenity_id)
);

CREATE TABLE space_amenity (                                  -- the equipment in one space
    space_id    int  NOT NULL REFERENCES space (space_id),
    amenity_id  int  NOT NULL REFERENCES amenity (amenity_id),
    quantity    int  NOT NULL DEFAULT 1 CHECK (quantity > 0),
    PRIMARY KEY (space_id, amenity_id)
);

-- =====================================================================  customers and credits
CREATE TABLE company (
    company_id      serial       PRIMARY KEY,
    name            text         NOT NULL UNIQUE,
    credit_balance  int          NOT NULL DEFAULT 0 CHECK (credit_balance >= 0),   -- never negative
    created_at      timestamptz  NOT NULL DEFAULT now()
);

CREATE TABLE team_plan (
    plan_id          serial  PRIMARY KEY,
    company_id       int     NOT NULL REFERENCES company (company_id),
    monthly_credits  int     NOT NULL CHECK (monthly_credits > 0),
    starts_on        date    NOT NULL,
    ends_on          date,                                    -- NULL = still running
    CHECK (ends_on IS NULL OR ends_on > starts_on)
);

CREATE TABLE member (
    member_id         serial       PRIMARY KEY,
    company_id        int          REFERENCES company (company_id),   -- NULL = individual member, pays by card
    email             text         NOT NULL UNIQUE,
    full_name         text         NOT NULL,
    home_location_id  int          NOT NULL REFERENCES location (location_id),
    joined_at         timestamptz  NOT NULL DEFAULT now()
);

-- =====================================================================  the main event table
CREATE TABLE booking (
    booking_id  bigserial    PRIMARY KEY,
    space_id    int          NOT NULL REFERENCES space (space_id),
    member_id   int          NOT NULL REFERENCES member (member_id),
    starts_at   timestamptz  NOT NULL,
    ends_at     timestamptz  NOT NULL,
    status      text         NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'cancelled')),
    created_at  timestamptz  NOT NULL DEFAULT now(),
    CHECK (ends_at > starts_at),
    CHECK (ends_at - starts_at <= interval '12 hours'),      -- no booking longer than one opening day
    -- never double-booked: two live bookings of one space may not overlap in time.
    -- '[)' = start included, end excluded, so 10:00-11:00 and 11:00-12:00 do not overlap.
    CONSTRAINT booking_no_overlap EXCLUDE USING gist (
        space_id WITH =,
        tstzrange(starts_at, ends_at, '[)') WITH &&
    ) WHERE (status = 'confirmed')
);

-- Opening hours and retired spaces (D1 assumption 4; added 16 Dec from the S12 AI pair block, work/ai-pair-s12/).
-- A CHECK sees only its own row, and both rules need the space's and the location's rows, so they are
-- triggers. AFTER, not BEFORE: the row's own CHECKs and the EXCLUDE run first and report what they
-- catch; an error here still undoes the whole statement, so book_space() leaves no debit behind.
-- Outside the hours means any of three: it starts before opening, it ends after closing, or it starts
-- and ends on different local days. 19:00 -> 07:00 passes both time tests, and the S12 version let it in.
-- Only INSERT and changes of space or time are checked: cancelling (a status change) is always allowed,
-- so the bookings of a retired space can still be cancelled. Members can only cancel (D2-access.sql).
CREATE FUNCTION booking_fits_its_space() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE active boolean; tz text; o time; c time;
BEGIN
    SELECT s.is_active, l.timezone, l.opens_at, l.closes_at INTO active, tz, o, c
    FROM space s JOIN location l USING (location_id)
    WHERE s.space_id = NEW.space_id;

    IF NOT active THEN
        RAISE EXCEPTION 'space % is not active: it takes no bookings', NEW.space_id;
    END IF;
    IF (NEW.starts_at AT TIME ZONE tz)::date <> (NEW.ends_at AT TIME ZONE tz)::date
       OR (NEW.starts_at AT TIME ZONE tz)::time < o
       OR (NEW.ends_at   AT TIME ZONE tz)::time > c THEN
        RAISE EXCEPTION 'booking is outside the opening hours of its location (% to % %)', o, c, tz;
    END IF;
    RETURN NULL;
END $$;

CREATE TRIGGER booking_fits_its_space AFTER INSERT OR UPDATE OF space_id, starts_at, ends_at ON booking
    FOR EACH ROW EXECUTE FUNCTION booking_fits_its_space();

-- The other side of the same rule, the S12 lesson: new hours or a new time zone can push bookings
-- outside without touching a booking row. Refused while any booking would fall outside. A location has
-- one pair of hours (D1 assumption 4), so past bookings count too; a chain that changes its hours would
-- keep them with a valid-from date instead.
CREATE FUNCTION location_hours_keep_bookings() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE bad int;
BEGIN
    SELECT count(*) INTO bad
    FROM booking b JOIN space s USING (space_id)
    WHERE s.location_id = NEW.location_id
      AND (   (b.starts_at AT TIME ZONE NEW.timezone)::date <> (b.ends_at AT TIME ZONE NEW.timezone)::date
           OR (b.starts_at AT TIME ZONE NEW.timezone)::time < NEW.opens_at
           OR (b.ends_at   AT TIME ZONE NEW.timezone)::time > NEW.closes_at);
    IF bad > 0 THEN
        RAISE EXCEPTION '% bookings would fall outside the new opening hours', bad;
    END IF;
    RETURN NULL;
END $$;

CREATE TRIGGER location_hours_keep_bookings AFTER UPDATE OF opens_at, closes_at, timezone ON location
    FOR EACH ROW EXECUTE FUNCTION location_hours_keep_bookings();

-- every credit movement, append-only. company.credit_balance is its running total, kept by a trigger.
CREATE TABLE credit_transaction (
    credit_tx_id  bigserial    PRIMARY KEY,
    company_id    int          NOT NULL REFERENCES company (company_id),
    booking_id    bigint       REFERENCES booking (booking_id),
    kind          text         NOT NULL CHECK (kind IN ('plan_grant', 'top_up', 'booking', 'refund', 'adjustment')),
    delta         int          NOT NULL CHECK (delta <> 0),
    created_at    timestamptz  NOT NULL DEFAULT now(),
    CHECK (
         (kind = 'booking'                 AND booking_id IS NOT NULL AND delta < 0)
      OR (kind = 'refund'                  AND booking_id IS NOT NULL AND delta > 0)
      OR (kind IN ('plan_grant', 'top_up') AND booking_id IS NULL     AND delta > 0)
      OR (kind = 'adjustment'              AND booking_id IS NULL)
    )
);
CREATE UNIQUE INDEX credit_tx_one_debit_per_booking  ON credit_transaction (booking_id) WHERE kind = 'booking';
CREATE UNIQUE INDEX credit_tx_one_refund_per_booking ON credit_transaction (booking_id) WHERE kind = 'refund';

-- Keep company.credit_balance = SUM(credit_transaction.delta) automatically. Session 5: if the database
-- can check a rule, the database checks it and the application does not; its own example was a balance
-- that must never go below zero while two withdrawals arrive at once, which is this rule.
-- The UPDATE below runs inside the same transaction as the INSERT: if it would take the balance below
-- 0, company's CHECK fails and the INSERT is rolled back with it.
CREATE FUNCTION credit_tx_apply() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE company SET credit_balance = credit_balance + NEW.delta WHERE company_id = NEW.company_id;
    RETURN NEW;
END $$;

CREATE TRIGGER credit_tx_apply AFTER INSERT ON credit_transaction
    FOR EACH ROW EXECUTE FUNCTION credit_tx_apply();

-- The ledger is append-only: a mistake is corrected by a new 'adjustment' row, never by editing history.
CREATE FUNCTION credit_tx_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'credit_transaction is append-only: add an adjustment row instead';
END $$;

CREATE TRIGGER credit_tx_append_only BEFORE UPDATE OR DELETE ON credit_transaction
    FOR EACH ROW EXECUTE FUNCTION credit_tx_append_only();

-- Cancelling gives the credits back (16 Dec). When a confirmed booking becomes cancelled, its debit is
-- refunded in full, in the same statement, the way book_space() charges it. seed.sql writes the same
-- refunds and Q6 counts them; until now nothing in the database wrote one when a member cancelled.
-- SECURITY DEFINER because the member who cancels may not write the ledger (D2-access.sql); search_path
-- pinned as for book_space(). A booking paid by card has no debit, so nothing is written: the card
-- refund belongs to the payment provider. At most one refund per booking (the partial UNIQUE above), so
-- cancelling again after an owner re-confirmed it refunds nothing more; re-confirming does not charge again.
CREATE FUNCTION booking_cancel_refund() RETURNS trigger LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
    INSERT INTO credit_transaction (company_id, booking_id, kind, delta)
    SELECT d.company_id, d.booking_id, 'refund', -d.delta
    FROM credit_transaction d
    WHERE d.booking_id = NEW.booking_id AND d.kind = 'booking'
      AND NOT EXISTS (SELECT 1 FROM credit_transaction r WHERE r.booking_id = NEW.booking_id AND r.kind = 'refund');
    RETURN NULL;
END $$;

CREATE TRIGGER booking_cancel_refund AFTER UPDATE OF status ON booking
    FOR EACH ROW WHEN (OLD.status = 'confirmed' AND NEW.status = 'cancelled')
    EXECUTE FUNCTION booking_cancel_refund();

-- =====================================================================  doors and Wi-Fi
CREATE TABLE access_event (
    access_event_id  bigserial    PRIMARY KEY,
    member_id        int          NOT NULL REFERENCES member (member_id),
    location_id      int          NOT NULL REFERENCES location (location_id),
    space_id         int,                                     -- NULL = the building door or Wi-Fi
    source           text         NOT NULL CHECK (source IN ('door', 'wifi')),
    occurred_at      timestamptz  NOT NULL,
    -- when a space is named it must be in this location (not checked when space_id is NULL)
    FOREIGN KEY (space_id, location_id) REFERENCES space (space_id, location_id)
);

-- =====================================================================  money
-- A card payment for one booking, or a company buying a plan or a top-up at a location's desk.
CREATE TABLE payment (
    payment_id    bigserial      PRIMARY KEY,
    kind          text           NOT NULL CHECK (kind IN ('booking', 'plan', 'top_up')),
    booking_id    bigint         REFERENCES booking (booking_id),
    company_id    int            REFERENCES company (company_id),
    location_id   int            REFERENCES location (location_id),
    amount_local  numeric(12,2)  NOT NULL CHECK (amount_local > 0),   -- currency: the location's
    paid_at       timestamptz    NOT NULL DEFAULT now(),
    CHECK (
         (kind = 'booking'          AND booking_id IS NOT NULL AND company_id IS NULL     AND location_id IS NULL)
      OR (kind IN ('plan', 'top_up') AND booking_id IS NULL     AND company_id IS NOT NULL AND location_id IS NOT NULL)
    )
);
CREATE UNIQUE INDEX payment_one_per_booking ON payment (booking_id) WHERE kind = 'booking';

CREATE TABLE exchange_rate (
    currency_code  char(3)        NOT NULL REFERENCES currency (currency_code),
    rate_date      date           NOT NULL,
    usd_per_unit   numeric(14,8)  NOT NULL CHECK (usd_per_unit > 0),   -- 1 THB = 0.0286 USD
    PRIMARY KEY (currency_code, rate_date)
);
