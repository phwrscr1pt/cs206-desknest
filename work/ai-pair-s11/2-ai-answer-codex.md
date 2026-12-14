Use the member ID from the authenticated server session for both queries. The location filter is an exact match on `location.name`. This implementation treats “upcoming” as confirmed bookings whose start time is in the future. Cancelling changes the booking status and frees the slot when the transaction commits. Credit and card refunds are outside this implementation because the schema does not specify a refund policy.

## PostgreSQL 17

This migration assumes the D2 tables are in `public` and `desknest_web` is a dedicated server login role. Provision that role through your usual database authentication setup. Run the migration as the trusted D2 table owner.

The two functions give the web role a narrow database interface. The web server still enforces member identity because the database role is shared across requests. Keep its credentials server-side. PostgreSQL recommends a safe `search_path` and revoking default `PUBLIC` execution in the same transaction that creates a `SECURITY DEFINER` function. [PostgreSQL 17 `CREATE FUNCTION`](https://www.postgresql.org/docs/17/sql-createfunction.html)

```sql
BEGIN;

CREATE SCHEMA desknest_api;
REVOKE ALL ON SCHEMA desknest_api FROM PUBLIC;
GRANT USAGE ON SCHEMA desknest_api TO desknest_web;

CREATE FUNCTION desknest_api.my_bookings(
    p_member_id integer,
    p_location_name text
)
RETURNS TABLE (
    booking_id bigint,
    space_name text,
    location_name text,
    starts_local timestamp without time zone,
    ends_local timestamp without time zone,
    location_timezone text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
    SELECT b.booking_id,
           s.name,
           l.name,
           b.starts_at AT TIME ZONE l.timezone,
           b.ends_at   AT TIME ZONE l.timezone,
           l.timezone
    FROM public.booking AS b
    JOIN public.space AS s ON s.space_id = b.space_id
    JOIN public.location AS l ON l.location_id = s.location_id
    WHERE b.member_id = p_member_id
      AND b.status = 'confirmed'
      AND b.starts_at > statement_timestamp()
      AND (p_location_name IS NULL OR l.name = p_location_name)
    ORDER BY b.starts_at, b.booking_id;
$$;

CREATE FUNCTION desknest_api.cancel_my_booking(
    p_member_id integer,
    p_booking_id bigint
)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
    WITH cancelled AS (
        UPDATE public.booking AS b
        SET status = 'cancelled'
        WHERE b.booking_id = p_booking_id
          AND b.member_id = p_member_id
          AND b.status = 'confirmed'
          AND b.starts_at > statement_timestamp()
        RETURNING b.booking_id
    )
    SELECT EXISTS (SELECT 1 FROM cancelled);
$$;

REVOKE ALL ON FUNCTION desknest_api.my_bookings(integer, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION desknest_api.cancel_my_booking(integer, bigint) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION desknest_api.my_bookings(integer, text) TO desknest_web;
GRANT EXECUTE ON FUNCTION desknest_api.cancel_my_booking(integer, bigint) TO desknest_web;

COMMIT;

-- Grant this if CONNECT is restricted. Substitute your database name.
-- GRANT CONNECT ON DATABASE desknest TO desknest_web;
```

The web role needs database `CONNECT`, schema `USAGE`, and the two `EXECUTE` grants above. Give it no direct table or sequence grants for this feature and keep it out of the owner role. The list compares and sorts by the original `timestamptz` values and converts only the displayed times to each location’s wall-clock time. The cancellation checks ownership and eligibility in the same `UPDATE`. A repeated cancellation or a booking owned by someone else produces the same result. [PostgreSQL 17 date/time functions](https://www.postgresql.org/docs/17/functions-datetime.html)

## Python with Flask and psycopg 3

Register this blueprint on your Flask app. It assumes your existing login flow sets `session["member_id"]` after authenticating the member, Flask has a strong `SECRET_KEY`, and `DESKNEST_DATABASE_URL` connects as `desknest_web`.

```python
import os
import secrets
from hmac import compare_digest

import psycopg
from flask import (
    Blueprint, abort, redirect, render_template, request, session, url_for,
)
from psycopg.rows import dict_row

bookings = Blueprint("bookings", __name__)


def current_member_id():
    member_id = session.get("member_id")
    if type(member_id) is not int:
        abort(401)
    return member_id


@bookings.get("/my-bookings")
def list_bookings():
    member_id = current_member_id()
    location = request.args.get("location") or None
    if "booking_csrf" not in session:
        session["booking_csrf"] = secrets.token_urlsafe(32)

    with psycopg.connect(
        os.environ["DESKNEST_DATABASE_URL"], row_factory=dict_row
    ) as conn:
        rows = conn.execute(
            "SELECT * FROM desknest_api.my_bookings(%s, %s)",
            (member_id, location),
        ).fetchall()

    return render_template(
        "my_bookings.html",
        bookings=rows,
        location=location or "",
        csrf_token=session["booking_csrf"],
    )


@bookings.post("/my-bookings/<int:booking_id>/cancel")
def cancel_booking(booking_id):
    member_id = current_member_id()
    expected = session.get("booking_csrf")
    submitted = request.form.get("csrf_token", "")
    if not expected or not compare_digest(expected.encode(), submitted.encode()):
        abort(403)

    if not 1 <= booking_id <= 2**63 - 1:
        abort(404)

    with psycopg.connect(os.environ["DESKNEST_DATABASE_URL"]) as conn:
        cancelled, = conn.execute(
            "SELECT desknest_api.cancel_my_booking(%s, %s)",
            (member_id, booking_id),
        ).fetchone()

    if not cancelled:
        abort(404, description="That booking is no longer available to cancel.")

    return redirect(
        url_for("bookings.list_bookings", location=request.form.get("location", "")),
        code=303,
    )
```

```python
app.register_blueprint(bookings)
```

### `templates/my_bookings.html`

```html
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>My bookings</title>
</head>
<body>
  <h1>My bookings</h1>

  <form method="get" action="{{ url_for('bookings.list_bookings') }}">
    <label for="location">Location name</label>
    <input id="location" name="location" value="{{ location }}">
    <button type="submit">Filter</button>
    {% if location %}
      <a href="{{ url_for('bookings.list_bookings') }}">Clear filter</a>
    {% endif %}
  </form>

  {% if bookings %}
    <table>
      <thead>
        <tr>
          <th scope="col">Space</th>
          <th scope="col">Location</th>
          <th scope="col">Start (local)</th>
          <th scope="col">End (local)</th>
          <th scope="col">Action</th>
        </tr>
      </thead>
      <tbody>
        {% for booking in bookings %}
          <tr>
            <td>{{ booking.space_name }}</td>
            <td>{{ booking.location_name }} ({{ booking.location_timezone }})</td>
            <td>{{ booking.starts_local.isoformat(sep=" ", timespec="minutes") }}</td>
            <td>{{ booking.ends_local.isoformat(sep=" ", timespec="minutes") }}</td>
            <td>
              <form method="post"
                    action="{{ url_for('bookings.cancel_booking',
                                       booking_id=booking.booking_id) }}">
                <input type="hidden" name="csrf_token" value="{{ csrf_token }}">
                <input type="hidden" name="location" value="{{ location }}">
                <button type="submit">Cancel booking</button>
              </form>
            </td>
          </tr>
        {% endfor %}
      </tbody>
    </table>
  {% else %}
    <p>No upcoming bookings match this view.</p>
  {% endif %}
</body>
</html>
```

The SQL was checked against the PostgreSQL 17 documentation. The migration and Flask routes have yet to be run against a DeskNest instance.
