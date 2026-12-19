"""
Disaster Management System - CMPE344 Term Project
Case: 6 February 2023 Kahramanmaraş earthquakes (Türkiye)

Flask web application:
  * login with hashed passwords, 4 user roles with different rights
  * 7 management screens (insert / update / delete / view):
      users, locations, disasters, shelters, victims, resources, allocations
  * dashboard, management reports (8 SQL queries), audit log
  * uses the stored procedures, functions and triggers from 03_plsql.sql

Run locally:  python app.py   ->  http://127.0.0.1:5000
"""
import os
import re
import secrets
from dataclasses import dataclass, field as dc_field
import time
from datetime import datetime, timedelta
from decimal import Decimal, InvalidOperation
from functools import wraps

import pymysql
from dotenv import load_dotenv
from flask import (Flask, abort, flash, redirect, render_template, request,
                   session, url_for)
from werkzeug.security import check_password_hash, generate_password_hash

load_dotenv()  # reads the .env file (database settings) when it exists

import db  # noqa: E402  (must be imported after load_dotenv)

app = Flask(__name__)
app.secret_key = os.getenv("SECRET_KEY") or secrets.token_hex(32)
app.config.update(
    SESSION_COOKIE_HTTPONLY=True,          # JavaScript cannot read the session cookie
    SESSION_COOKIE_SAMESITE="Lax",         # cookie not sent by other sites' forms
    # On Railway the site runs on HTTPS, so the cookie is only ever sent over HTTPS.
    SESSION_COOKIE_SECURE=bool(os.getenv("RAILWAY_ENVIRONMENT") or os.getenv("RAILWAY_ENVIRONMENT_NAME")),
    PERMANENT_SESSION_LIFETIME=timedelta(minutes=30),  # signed out after 30 minutes without activity
)

# Brute-force protection: after MAX_FAILED wrong passwords for one username
# (or from one address), further attempts are refused for LOCK_SECONDS.
MAX_FAILED, LOCK_SECONDS = 5, 300
_failed_logins = {}   # key -> (count, time of first failure)


def _login_locked(*keys):
    now = time.time()
    for key in keys:
        count, first = _failed_logins.get(key, (0, now))
        if now - first > LOCK_SECONDS:
            _failed_logins.pop(key, None)
        elif count >= MAX_FAILED:
            return int(LOCK_SECONDS - (now - first)) + 1
    return 0


def _login_failed(*keys):
    now = time.time()
    for key in keys:
        count, first = _failed_logins.get(key, (0, now))
        if now - first > LOCK_SECONDS:
            count, first = 0, now
        _failed_logins[key] = (count + 1, first)


def _rate_limited(key, limit, window=600):
    """True when `key` (for example an address) was used `limit` times within `window` seconds."""
    now = time.time()
    count, first = _failed_logins.get(key, (0, now))
    if now - first > window:
        count, first = 0, now
    _failed_logins[key] = (count + 1, first)
    return count + 1 > limit


def client_address():
    # On Railway the real address is the last entry the proxy adds to X-Forwarded-For.
    return request.headers.get("X-Forwarded-For", request.remote_addr or "").split(",")[-1].strip()


def password_problem(password):
    """Return a message if the password is too weak, otherwise None."""
    if len(password) < 8:
        return "The password must be at least 8 characters."
    if len(password) > 128:
        return "The password must be at most 128 characters."
    if not re.search(r"[A-Za-z]", password) or not re.search(r"[0-9]", password):
        return "The password must contain at least one letter and one number."
    return None


AUTH_PAGES = {"login", "register", "forgot_password"}


@app.after_request
def security_headers(response):
    response.headers.setdefault("X-Frame-Options", "DENY")
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    response.headers.setdefault("Referrer-Policy", "same-origin")
    if request.endpoint in AUTH_PAGES:
        response.headers["Cache-Control"] = "no-store"
    return response
app.teardown_appcontext(db.close_db)

# ---------------------------------------------------------------------
# Roles (must match the roles table)
# ---------------------------------------------------------------------
ADMIN, COORD, FIELD, VIEWER = "Admin", "Coordinator", "Field Staff", "Viewer"
ALL_ROLES = {ADMIN, COORD, FIELD, VIEWER}
STAFF = {ADMIN, COORD, FIELD}
MANAGERS = {ADMIN, COORD}


# ---------------------------------------------------------------------
# Screen definitions: one entry per table that has a management screen
# ---------------------------------------------------------------------
@dataclass
class Field:
    name: str
    label: str
    type: str = "text"     # text, textarea, int, decimal, datetime, enum, fk, bool, password
    required: bool = False
    options: list = dc_field(default_factory=list)   # for enum
    options_sql: str = ""                            # for fk: SELECT value, label
    default: object = None
    help: str = ""
    maxlength: int = 0
    min: object = None
    max: object = None
    step: str = ""


ENTITIES = {
    "users": dict(
        title="Users", singular="User", table="users", pk="user_id", icon="shield",
        view_roles={ADMIN}, create_roles={ADMIN}, update_roles={ADMIN}, delete_roles={ADMIN},
        list_sql="""SELECT u.user_id, u.username, u.full_name, u.email, u.phone,
                           r.role_name, IF(u.is_active = 1, 'Yes', 'No') AS active, u.created_at
                      FROM users u JOIN roles r ON r.role_id = u.role_id
                     ORDER BY u.user_id""",
        columns=[("user_id", "ID"), ("username", "Username"), ("full_name", "Full name"),
                 ("email", "Email"), ("phone", "Phone"), ("role_name", "Role"),
                 ("active", "Active"), ("created_at", "Created")],
        fields=[
            Field("username", "Username", required=True, maxlength=50,
                  help="Letters, numbers, dot, dash or underscore."),
            Field("full_name", "Full name", required=True, maxlength=100),
            Field("email", "Email", required=True, maxlength=100),
            Field("phone", "Phone", maxlength=20),
            Field("role_id", "Role", "fk", required=True,
                  options_sql="SELECT role_id AS value, role_name AS label FROM roles ORDER BY role_id"),
            Field("is_active", "Account active", "bool", default=1),
            Field("password", "Password", "password",
                  help="Minimum 8 characters. When editing, leave empty to keep the current password."),
        ],
    ),
    "locations": dict(
        title="Locations", singular="Location", table="locations", pk="location_id", icon="pin",
        view_roles=ALL_ROLES, create_roles=MANAGERS, update_roles=MANAGERS, delete_roles=MANAGERS,
        list_sql="""SELECT location_id, country, province, district, address, latitude, longitude
                      FROM locations ORDER BY location_id""",
        columns=[("location_id", "ID"), ("country", "Country"), ("province", "Province"),
                 ("district", "District"), ("address", "Address"),
                 ("latitude", "Latitude"), ("longitude", "Longitude")],
        fields=[
            Field("country", "Country", required=True, maxlength=60, default="Türkiye"),
            Field("province", "Province", required=True, maxlength=60),
            Field("district", "District", maxlength=60),
            Field("address", "Address / description", maxlength=150),
            Field("latitude", "Latitude", "decimal", min=-90, max=90, step="0.000001"),
            Field("longitude", "Longitude", "decimal", min=-180, max=180, step="0.000001"),
        ],
    ),
    "disasters": dict(
        title="Disasters", singular="Disaster", table="disasters", pk="disaster_id", icon="activity",
        view_roles=ALL_ROLES, create_roles=MANAGERS, update_roles=MANAGERS, delete_roles=MANAGERS,
        list_sql="""SELECT d.disaster_id, d.title, d.disaster_type, d.magnitude, d.severity, d.status,
                           CONCAT(l.province, IFNULL(CONCAT(' / ', l.district), '')) AS location,
                           d.started_at, d.source_ref
                      FROM disasters d JOIN locations l ON l.location_id = d.location_id
                     ORDER BY d.started_at""",
        columns=[("disaster_id", "ID"), ("title", "Title"), ("disaster_type", "Type"),
                 ("magnitude", "Mw"), ("severity", "Severity"), ("status", "Status"),
                 ("location", "Location"), ("started_at", "Started (UTC)"),
                 ("source_ref", "Source")],
        fields=[
            Field("title", "Title", required=True, maxlength=100),
            Field("disaster_type", "Type", "enum", required=True,
                  options=["Earthquake", "Aftershock", "Flood", "Wildfire", "Storm", "Landslide", "Other"]),
            Field("severity", "Severity", "enum", required=True,
                  options=["Low", "Medium", "High", "Critical"], default="Medium"),
            Field("status", "Status", "enum", required=True,
                  options=["Active", "Contained", "Resolved"], default="Active"),
            Field("magnitude", "Magnitude (Mw)", "decimal", min=0, max=10, step="0.1",
                  help="Earthquakes only."),
            Field("depth_km", "Depth (km)", "decimal", min=0, step="0.1"),
            Field("location_id", "Location", "fk", required=True,
                  options_sql="""SELECT location_id AS value,
                                        CONCAT(province, IFNULL(CONCAT(' / ', district), '')) AS label
                                   FROM locations ORDER BY province, district"""),
            Field("started_at", "Started at (UTC)", "datetime", required=True),
            Field("ended_at", "Ended at (UTC)", "datetime"),
            Field("description", "Description", "textarea"),
            Field("source_ref", "Source reference", maxlength=100,
                  help="For example: USGS us6000jllz"),
            Field("reported_by", "Reported by", "fk",
                  options_sql="SELECT user_id AS value, full_name AS label FROM users ORDER BY full_name"),
        ],
    ),
    "shelters": dict(
        title="Shelters", singular="Shelter", table="shelters", pk="shelter_id", icon="tent",
        view_roles=ALL_ROLES, create_roles=MANAGERS, update_roles=STAFF, delete_roles=MANAGERS,
        list_sql="""SELECT s.shelter_id, s.name,
                           CONCAT(l.province, IFNULL(CONCAT(' / ', l.district), '')) AS location,
                           s.capacity, s.current_occupancy,
                           fn_shelter_occupancy_pct(s.shelter_id) AS occupancy_pct,
                           s.status, s.contact_phone
                      FROM shelters s JOIN locations l ON l.location_id = s.location_id
                     ORDER BY s.shelter_id""",
        columns=[("shelter_id", "ID"), ("name", "Name"), ("location", "Location"),
                 ("capacity", "Capacity"), ("current_occupancy", "Occupancy"),
                 ("occupancy_pct", "Full %"), ("status", "Status"), ("contact_phone", "Phone")],
        fields=[
            Field("name", "Name", required=True, maxlength=100),
            Field("location_id", "Location", "fk", required=True,
                  options_sql="""SELECT location_id AS value,
                                        CONCAT(province, IFNULL(CONCAT(' / ', district), '')) AS label
                                   FROM locations ORDER BY province, district"""),
            Field("capacity", "Capacity", "int", required=True, min=1),
            Field("current_occupancy", "Current occupancy", "int", required=True, min=0, default=0,
                  help="Updated automatically by triggers when victims are registered or moved."),
            Field("contact_phone", "Contact phone", maxlength=20),
            Field("status", "Status", "enum", required=True,
                  options=["Open", "Full", "Closed"], default="Open"),
        ],
    ),
    "victims": dict(
        title="Victims", singular="Victim", table="victims", pk="victim_id", icon="users",
        view_roles=STAFF, create_roles=STAFF, update_roles=STAFF, delete_roles=MANAGERS,
        list_sql="""SELECT v.victim_id, v.full_name, v.age, v.gender, v.health_status,
                           d.title AS disaster, IFNULL(s.name, '—') AS shelter, v.registered_at
                      FROM victims v
                      JOIN disasters d ON d.disaster_id = v.disaster_id
                      LEFT JOIN shelters s ON s.shelter_id = v.shelter_id
                     ORDER BY v.victim_id""",
        columns=[("victim_id", "ID"), ("full_name", "Full name"), ("age", "Age"),
                 ("gender", "Gender"), ("health_status", "Health"), ("disaster", "Disaster"),
                 ("shelter", "Shelter"), ("registered_at", "Registered")],
        fields=[
            Field("full_name", "Full name", required=True, maxlength=100),
            Field("age", "Age", "int", min=0, max=120),
            Field("gender", "Gender", "enum", options=["Male", "Female", "Other"]),
            Field("health_status", "Health status", "enum", required=True,
                  options=["Safe", "Injured", "Critical", "Missing", "Deceased"], default="Safe",
                  help="Missing or deceased people are removed from shelters automatically."),
            Field("disaster_id", "Disaster", "fk", required=True,
                  options_sql="SELECT disaster_id AS value, title AS label FROM disasters ORDER BY started_at"),
            Field("shelter_id", "Shelter", "fk",
                  options_sql="""SELECT shelter_id AS value,
                                        CONCAT(name, ' (', current_occupancy, '/', capacity, ', ', status, ')') AS label
                                   FROM shelters ORDER BY name""",
                  help="Full or closed shelters are rejected by the database trigger."),
        ],
    ),
    "resources": dict(
        title="Resources", singular="Resource", table="resources", pk="resource_id", icon="package",
        view_roles=ALL_ROLES, create_roles=MANAGERS, update_roles=MANAGERS, delete_roles=MANAGERS,
        list_sql="""SELECT resource_id, name, category, unit, quantity_available, unit_cost
                      FROM resources ORDER BY category, name""",
        columns=[("resource_id", "ID"), ("name", "Name"), ("category", "Category"),
                 ("unit", "Unit"), ("quantity_available", "In stock"), ("unit_cost", "Unit cost (USD)")],
        fields=[
            Field("name", "Name", required=True, maxlength=100),
            Field("category", "Category", "enum", required=True,
                  options=["Food", "Water", "Medical", "Shelter", "Clothing", "Equipment"]),
            Field("unit", "Unit", required=True, maxlength=20, default="piece"),
            Field("quantity_available", "Quantity in stock", "int", required=True, min=0, default=0),
            Field("unit_cost", "Unit cost (USD)", "decimal", required=True, min=0, step="0.01", default="0.00"),
        ],
    ),
    "allocations": dict(
        title="Allocations", singular="Allocation", table="resource_allocations", pk="allocation_id", icon="truck",
        view_roles=ALL_ROLES, create_roles=MANAGERS, update_roles=MANAGERS, delete_roles=MANAGERS,
        list_sql="""SELECT a.allocation_id, r.name AS resource, a.quantity, r.unit,
                           d.title AS disaster, IFNULL(s.name, '—') AS shelter,
                           IFNULL(u.full_name, '—') AS allocated_by, a.allocated_at, a.notes
                      FROM resource_allocations a
                      JOIN resources r ON r.resource_id = a.resource_id
                      JOIN disasters d ON d.disaster_id = a.disaster_id
                      LEFT JOIN shelters s ON s.shelter_id = a.shelter_id
                      LEFT JOIN users u ON u.user_id = a.allocated_by
                     ORDER BY a.allocated_at DESC""",
        columns=[("allocation_id", "ID"), ("resource", "Resource"), ("quantity", "Quantity"),
                 ("unit", "Unit"), ("disaster", "Disaster"), ("shelter", "Shelter"),
                 ("allocated_by", "By"), ("allocated_at", "Date"), ("notes", "Notes")],
        fields=[
            Field("resource_id", "Resource", "fk", required=True,
                  options_sql="""SELECT resource_id AS value,
                                        CONCAT(name, ' (in stock: ', quantity_available, ' ', unit, ')') AS label
                                   FROM resources ORDER BY name"""),
            Field("disaster_id", "Disaster", "fk", required=True,
                  options_sql="SELECT disaster_id AS value, title AS label FROM disasters ORDER BY started_at"),
            Field("shelter_id", "Shelter", "fk",
                  options_sql="SELECT shelter_id AS value, name AS label FROM shelters ORDER BY name",
                  help="Leave empty if delivered directly in the field."),
            Field("quantity", "Quantity", "int", required=True, min=1,
                  help="The trigger refuses the allocation if there is not enough stock."),
            Field("notes", "Notes", maxlength=255),
        ],
    ),
}

NAV_ORDER = ["disasters", "locations", "shelters", "victims", "resources", "allocations", "users"]

# Friendly messages for CHECK constraints defined in 01_schema.sql
CHECK_MESSAGES = {
    "chk_shelters_occupancy": "Occupancy must be between 0 and the shelter's capacity.",
    "chk_shelters_capacity": "Capacity must be greater than 0.",
    "chk_disasters_dates": "The end time cannot be before the start time.",
    "chk_disasters_mag": "Magnitude must be between 0 and 10.",
    "chk_disasters_depth": "Depth cannot be negative.",
    "chk_victims_age": "Age must be between 0 and 120.",
    "chk_resources_qty": "Stock quantity cannot be negative.",
    "chk_resources_cost": "Unit cost cannot be negative.",
    "chk_alloc_quantity": "Quantity must be greater than 0.",
    "chk_loc_latitude": "Latitude must be between -90 and 90.",
    "chk_loc_longitude": "Longitude must be between -180 and 180.",
}


def db_error_message(error):
    """Turn a MySQL error into a clear message for the user."""
    code = error.args[0] if error.args else None
    text = error.args[1] if len(error.args) > 1 else str(error)
    if code == 1644:                       # SIGNAL from our triggers
        return text
    if code == 1451:
        return ("This record cannot be deleted because other records use it "
                "(for example victims, shelters or allocations).")
    if code == 1452:
        return "The selected related record does not exist."
    if code == 1062:
        match = re.search(r"Duplicate entry '(.+?)'", text)
        value = match.group(1) if match else "this value"
        return f"A record with '{value}' already exists. Please use a different value."
    if code == 3819:
        match = re.search(r"constraint '(\w+)'", text)
        name = match.group(1) if match else ""
        return CHECK_MESSAGES.get(name, "A value is outside the allowed range.")
    if code == 1406:
        return "A text value is too long."
    return f"Database error: {text}"


# ---------------------------------------------------------------------
# Security helpers: login, roles, CSRF protection
# ---------------------------------------------------------------------
def current_role():
    return session.get("role")


def login_required(view):
    @wraps(view)
    def wrapper(*args, **kwargs):
        if "user_id" not in session:
            if request.path == "/":
                return redirect(url_for("login"))
            flash("Please sign in to continue.", "info")
            return redirect(url_for("login", next=request.path))
        return view(*args, **kwargs)
    return wrapper


def roles_required(*roles):
    def decorator(view):
        @wraps(view)
        def wrapper(*args, **kwargs):
            if current_role() not in roles:
                abort(403)
            return view(*args, **kwargs)
        return login_required(wrapper)
    return decorator


def csrf_token():
    if "csrf" not in session:
        session["csrf"] = secrets.token_hex(16)
    return session["csrf"]


@app.before_request
def check_csrf():
    if request.method == "POST":
        sent = request.form.get("csrf_token", "")
        if not sent or not secrets.compare_digest(sent, session.get("csrf", "")):
            abort(400, description="Your form expired. Please go back, reload the page and try again.")


@app.context_processor
def template_helpers():
    def can(entity_key, action):
        entity = ENTITIES.get(entity_key)
        return bool(entity) and current_role() in entity[f"{action}_roles"]
    return dict(csrf_token=csrf_token, can=can, ENTITIES=ENTITIES, NAV_ORDER=NAV_ORDER,
                role=current_role(), MANAGERS=MANAGERS, STAFF=STAFF)


@app.template_filter("show")
def show_value(value):
    """Display a database value nicely in tables."""
    if value is None or value == "":
        return "—"
    if isinstance(value, datetime):
        return value.strftime("%Y-%m-%d %H:%M")
    if isinstance(value, Decimal):
        exponent = value.as_tuple().exponent
        if exponent == -2:                       # money and percentages
            return f"{value:,.2f}"
        if exponent < -2:                        # coordinates: drop trailing zeros
            return f"{value.normalize():f}"
        if exponent >= 0:                        # whole numbers from SUM(): 14910 -> 14,910
            return f"{value:,.0f}"
        return str(value)                        # e.g. magnitude 7.8
    if isinstance(value, int) and not isinstance(value, bool):
        return f"{value:,}"
    return value


# ---------------------------------------------------------------------
# Form handling
# ---------------------------------------------------------------------
def parse_value(f, raw):
    """Check one form value and convert it to the right Python type."""
    if f.type == "bool":
        return 1 if raw else 0
    raw = (raw or "").strip()
    if raw == "":
        if f.required:
            raise ValueError(f"{f.label} is required.")
        return None
    if f.type in ("int", "fk"):
        try:
            value = int(raw)
        except ValueError:
            raise ValueError(f"{f.label} must be a whole number.")
    elif f.type == "decimal":
        try:
            value = Decimal(raw)
        except InvalidOperation:
            raise ValueError(f"{f.label} must be a number.")
    elif f.type == "datetime":
        try:
            value = datetime.fromisoformat(raw)
        except ValueError:
            raise ValueError(f"{f.label} must be a valid date and time.")
    elif f.type == "enum":
        if raw not in f.options:
            raise ValueError(f"{f.label}: please choose a value from the list.")
        value = raw
    else:
        if f.maxlength and len(raw) > f.maxlength:
            raise ValueError(f"{f.label} can be at most {f.maxlength} characters.")
        value = raw
    if f.min is not None and value < f.min:
        raise ValueError(f"{f.label} must be at least {f.min}.")
    if f.max is not None and value > f.max:
        raise ValueError(f"{f.label} must be at most {f.max}.")
    return value


def read_form(entity, is_new):
    """Read and validate all fields. Returns (values, errors)."""
    values, errors = {}, []
    for f in entity["fields"]:
        if f.type == "password":
            pw = request.form.get(f.name, "")
            if is_new and not pw:
                errors.append("Password is required for a new user.")
            elif pw and len(pw) < 8:
                errors.append("Password must be at least 8 characters.")
            elif pw:
                values["password_hash"] = generate_password_hash(pw)
            continue
        try:
            values[f.name] = parse_value(f, request.form.get(f.name))
        except ValueError as e:
            errors.append(str(e))
    if "username" in values and values["username"] and not re.fullmatch(r"[A-Za-z0-9._-]+", values["username"]):
        errors.append("Username can contain only letters, numbers, dot, dash and underscore.")
    if "email" in values and values["email"] and not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", values["email"]):
        errors.append("Please enter a valid email address.")
    return values, errors


def load_options(entity):
    """Load dropdown lists for foreign-key fields."""
    return {f.name: db.query(f.options_sql) for f in entity["fields"] if f.type == "fk"}


def form_value(f, record):
    """Value to show in a form input."""
    value = record.get(f.name) if record else None
    if value is None:
        return "" if record else ("" if f.default is None else f.default)
    if f.type == "datetime" and isinstance(value, datetime):
        return value.strftime("%Y-%m-%dT%H:%M:%S")
    return value


app.jinja_env.globals["form_value"] = form_value

# Line icons (inline SVG, no external files). Each entry is the inner SVG markup.
ICONS = {
    "grid": '<rect x="3" y="3" width="7" height="9" rx="1"/><rect x="14" y="3" width="7" height="5" rx="1"/>'
            '<rect x="14" y="12" width="7" height="9" rx="1"/><rect x="3" y="16" width="7" height="5" rx="1"/>',
    "activity": '<path d="M22 12h-4l-3 9L9 3l-3 9H2"/>',
    "pin": '<path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0Z"/><circle cx="12" cy="10" r="3"/>',
    "tent": '<path d="M3.5 21 14 3"/><path d="M20.5 21 10 3"/><path d="M15.5 21 12 15l-3.5 6"/><path d="M2 21h20"/>',
    "users": '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/>'
             '<path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>',
    "package": '<path d="m7.5 4.27 9 5.15"/><path d="M21 8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8'
               'a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z"/><path d="m3.3 7 8.7 5 8.7-5"/><path d="M12 22V12"/>',
    "truck": '<path d="M14 18V6a2 2 0 0 0-2-2H4a2 2 0 0 0-2 2v11a1 1 0 0 0 1 1h2"/><path d="M15 18H9"/>'
             '<path d="M19 18h2a1 1 0 0 0 1-1v-3.65a1 1 0 0 0-.22-.62l-3.48-4.35A1 1 0 0 0 17.52 8H14"/>'
             '<circle cx="17" cy="18" r="2"/><circle cx="7" cy="18" r="2"/>',
    "shield": '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10Z"/><path d="m9 12 2 2 4-4"/>',
    "chart": '<path d="M3 3v18h18"/><path d="M8 17v-5"/><path d="M13 17V8"/><path d="M18 17v-9"/>',
    "map": '<path d="M14.1 5.55a2 2 0 0 0 1.8 0l3.65-1.83A1 1 0 0 1 21 4.62v12.76a1 1 0 0 1-.55.9l-4.56 2.27'
           'a2 2 0 0 1-1.78 0l-4.22-2.1a2 2 0 0 0-1.78 0l-3.66 1.83A1 1 0 0 1 3 19.38V6.62a1 1 0 0 1 .55-.9'
           'l4.56-2.27a2 2 0 0 1 1.78 0Z"/><path d="M15 5.76v15"/><path d="M9 3.24v15"/>',
    "log": '<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v5h6"/>'
           '<path d="M8 13h8"/><path d="M8 17h5"/>',
    "plus": '<path d="M12 5v14"/><path d="M5 12h14"/>',
    "search": '<circle cx="11" cy="11" r="7"/><path d="m21 21-4.3-4.3"/>',
    "edit": '<path d="M12 20h9"/><path d="M16.5 3.5a2.12 2.12 0 0 1 3 3L7 19l-4 1 1-4Z"/>',
    "trash": '<path d="M3 6h18"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6"/><path d="M8 6V4a2 2 0 0 1 2-2h4'
             'a2 2 0 0 1 2 2v2"/>',
    "logout": '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5"/><path d="M21 12H9"/>',
    "sun": '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41'
           'M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/>',
    "moon": '<path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/>',
    "menu": '<path d="M4 6h16M4 12h16M4 18h16"/>',
    "close": '<path d="M18 6 6 18M6 6l12 12"/>',
    "alert": '<path d="m21.73 18-8-14a2 2 0 0 0-3.46 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3"/>'
             '<path d="M12 9v4"/><path d="M12 17h.01"/>',
    "check": '<circle cx="12" cy="12" r="10"/><path d="m9 12 2 2 4-4"/>',
    "info": '<circle cx="12" cy="12" r="10"/><path d="M12 16v-4"/><path d="M12 8h.01"/>',
    "download": '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m7 10 5 5 5-5"/><path d="M12 15V3"/>',
    "printer": '<path d="M6 9V2h12v7"/><path d="M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2"/>'
               '<rect x="6" y="14" width="12" height="8"/>',
    "heart": '<path d="M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2'
             'A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z"/>',
    "dollar": '<path d="M12 2v20"/><path d="M17 5H9.5a3.5 3.5 0 0 0 0 7h5a3.5 3.5 0 0 1 0 7H6"/>',
    "home": '<path d="m3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"/><path d="M9 22V12h6v10"/>',
    "arrow": '<path d="M5 12h14"/><path d="m12 5 7 7-7 7"/>',
    "move": '<path d="M5 9l-3 3 3 3"/><path d="M19 9l3 3-3 3"/><path d="M2 12h20"/>',
    "key": '<circle cx="7.5" cy="15.5" r="5.5"/><path d="m21 2-9.6 9.6"/><path d="m15.5 7.5 3 3L22 7l-3-3"/>',
    "user": '<circle cx="12" cy="8" r="4"/><path d="M20 21a8 8 0 0 0-16 0"/>',
    "eye": '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/>',
    "list": '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
    "mail": '<rect x="2" y="4" width="20" height="16" rx="2"/><path d="m22 7-10 6L2 7"/>',
    "lock": '<rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>',
}


def icon(name, size=18, cls=""):
    """Return an inline SVG icon (used in templates as {{ icon('tent') }})."""
    from markupsafe import Markup
    inner = ICONS.get(name, ICONS["info"])
    return Markup(
        f'<svg class="icon {cls}" width="{size}" height="{size}" viewBox="0 0 24 24" fill="none" '
        f'stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" '
        f'aria-hidden="true">{inner}</svg>')


app.jinja_env.globals["icon"] = icon


@app.template_filter("sortkey")
def sort_key(value):
    """Raw value used by the table sorting script (numbers and dates sort correctly)."""
    if value is None:
        return ""
    if isinstance(value, datetime):
        return value.strftime("%Y-%m-%d %H:%M:%S")
    if isinstance(value, (int, float, Decimal)) and not isinstance(value, bool):
        return str(value)
    return str(value)


@app.template_filter("initials")
def initials(name):
    parts = [p for p in str(name or "").split() if p]
    return ("".join(p[0] for p in parts[:2]) or "?").upper()


def get_entity(key):
    entity = ENTITIES.get(key)
    if not entity:
        abort(404)
    return entity


def require(entity, action):
    if current_role() not in entity[f"{action}_roles"]:
        abort(403)


# ---------------------------------------------------------------------
# Login / logout
# ---------------------------------------------------------------------
@app.route("/login", methods=["GET", "POST"])
def login():
    if "user_id" in session:
        return redirect(url_for("dashboard"))
    if request.method == "POST":
        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")
        if not username or not password:
            flash("Enter your username (or email) and your password.", "danger")
            return render_template("login.html", username=username)
        keys = ("user:" + username.lower(), "ip:" + client_address())
        wait = _login_locked(*keys)
        if wait:
            flash(f"Too many failed sign-in attempts. Try again in {wait // 60 + 1} minute(s).", "danger")
            return render_template("login.html", username=username), 429
        user = db.query_one(
            """SELECT u.user_id, u.username, u.full_name, u.password_hash, u.is_active, r.role_name
                 FROM users u JOIN roles r ON r.role_id = u.role_id
                WHERE u.username = %s OR u.email = %s
                LIMIT 1""", (username, username))
        if user and check_password_hash(user["password_hash"], password):
            if not user["is_active"]:
                flash("This account is not active yet (waiting for approval) or has been disabled. "
                      "Please contact the system administrator.", "danger")
            else:
                session.clear()
                _failed_logins.pop(keys[0], None)
                session.permanent = True
                session.update(user_id=user["user_id"], username=user["username"],
                               full_name=user["full_name"], role=user["role_name"])
                flash(f"Welcome, {user['full_name']}!", "success")
                next_url = request.args.get("next", "")
                if not next_url.startswith("/") or next_url.startswith("//"):
                    next_url = url_for("dashboard")
                return redirect(next_url)
        else:
            _login_failed(*keys)
            flash("Wrong username or password.", "danger")
        return render_template("login.html", username=username)
    return render_template("login.html", username="")


# ---------------------------------------------------------------------
# Request access (self sign-up). New accounts are Viewers and stay
# inactive until an Admin approves them on the Users screen.
# ---------------------------------------------------------------------
@app.route("/register", methods=["GET", "POST"])
def register():
    if "user_id" in session:
        return redirect(url_for("dashboard"))
    form = {k: request.form.get(k, "").strip() for k in ("full_name", "username", "email", "phone")}
    if request.method == "POST":
        password = request.form.get("password", "")
        confirm = request.form.get("confirm_password", "")
        problem = None
        if not form["full_name"] or not form["username"] or not form["email"] or not password:
            problem = "Please fill in all required fields."
        elif len(form["full_name"]) > 100:
            problem = "The full name is too long."
        elif not re.fullmatch(r"[A-Za-z0-9._-]{3,50}", form["username"]):
            problem = "The username must be 3-50 characters: letters, numbers, dot, dash or underscore."
        elif len(form["email"]) > 100 or not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", form["email"]):
            problem = "Please enter a valid email address."
        elif form["phone"] and not re.fullmatch(r"[0-9+()\s-]{5,20}", form["phone"]):
            problem = "Please enter a valid phone number, or leave it empty."
        else:
            problem = password_problem(password)
            if not problem and password != confirm:
                problem = "The two passwords do not match."
        if not problem and _rate_limited("register:" + client_address(), 3):
            problem = "Too many requests from this computer. Please try again later."
        if not problem:
            taken = db.query_one("SELECT username, email FROM users WHERE username = %s OR email = %s LIMIT 1",
                                 (form["username"], form["email"]))
            if taken:
                problem = ("This username is already taken." if taken["username"].lower() == form["username"].lower()
                           else "An account with this email already exists.")
        if problem:
            flash(problem, "danger")
        else:
            viewer = db.query_one("SELECT role_id FROM roles WHERE role_name = 'Viewer'")
            try:
                new_id = db.execute(
                    """INSERT INTO users (username, password_hash, full_name, email, phone, role_id, is_active)
                       VALUES (%s, %s, %s, %s, %s, %s, 0)""",
                    (form["username"], generate_password_hash(password), form["full_name"],
                     form["email"], form["phone"] or None, viewer["role_id"]))
                db.execute("INSERT INTO audit_log (table_name, action, record_id, details) VALUES (%s, %s, %s, %s)",
                           ("users", "INSERT", new_id or 0,
                            f"Access request from {form['username']} (waiting for approval)"))
            except pymysql.MySQLError as error:
                flash(db_error_message(error), "danger")
                return render_template("register.html", form=form)
            flash("Your request has been sent. You can sign in after an administrator approves your account.",
                  "success")
            return redirect(url_for("login"))
    return render_template("register.html", form=form)


# ---------------------------------------------------------------------
# Forgot password: the request is recorded for the Admin, who sets a
# temporary password on the Users screen. The answer is always the same,
# so the page does not reveal which accounts exist.
# ---------------------------------------------------------------------
@app.route("/forgot-password", methods=["GET", "POST"])
def forgot_password():
    if "user_id" in session:
        return redirect(url_for("account"))
    if request.method == "POST":
        identifier = request.form.get("identifier", "").strip()
        if not identifier:
            flash("Enter your username or email.", "danger")
            return render_template("forgot.html")
        if not _rate_limited("forgot:" + client_address(), 5):
            user = db.query_one("SELECT user_id, username FROM users WHERE username = %s OR email = %s LIMIT 1",
                                (identifier, identifier))
            if user:
                db.execute("INSERT INTO audit_log (table_name, action, record_id, details) VALUES (%s, %s, %s, %s)",
                           ("users", "UPDATE", user["user_id"],
                            f"Password reset requested by {user['username']}"))
        flash("If this account exists, the administrator has been notified and will send you a temporary "
              "password. After signing in, change it on the My account page.", "success")
        return redirect(url_for("login"))
    return render_template("forgot.html")


@app.route("/logout", methods=["POST"])
def logout():
    session.clear()
    flash("You have been logged out.", "info")
    return redirect(url_for("login"))


# ---------------------------------------------------------------------
# Dashboard (uses functions fn_shelter_occupancy_pct and fn_disaster_total_cost)
# ---------------------------------------------------------------------
@app.route("/")
@login_required
def dashboard():
    stats = db.query_one("""
        SELECT (SELECT COUNT(*) FROM disasters WHERE status <> 'Resolved')            AS open_disasters,
               (SELECT COUNT(*) FROM victims)                                          AS victims,
               (SELECT COUNT(*) FROM victims WHERE health_status IN ('Missing','Critical')) AS urgent,
               (SELECT IFNULL(SUM(current_occupancy), 0) FROM shelters)                AS sheltered,
               (SELECT IFNULL(SUM(capacity), 0) FROM shelters WHERE status <> 'Closed') AS capacity,
               (SELECT IFNULL(SUM(fn_disaster_total_cost(disaster_id)), 0) FROM disasters) AS aid_cost
    """)
    shelters = db.query("""
        SELECT s.name, l.province, s.capacity, s.current_occupancy, s.status,
               fn_shelter_occupancy_pct(s.shelter_id) AS pct
          FROM shelters s JOIN locations l ON l.location_id = s.location_id
         ORDER BY pct DESC LIMIT 6""")
    disasters = db.query("""
        SELECT disaster_id, title, disaster_type, magnitude, severity, status, started_at,
               fn_victim_count(disaster_id, NULL) AS victims,
               fn_disaster_total_cost(disaster_id) AS cost
          FROM disasters ORDER BY started_at""")
    health = {r["health_status"]: r["n"] for r in db.query(
        "SELECT health_status, COUNT(*) AS n FROM victims GROUP BY health_status")}
    health_order = ["Safe", "Injured", "Critical", "Missing", "Deceased"]
    categories = db.query("""
        SELECT r.category, SUM(a.quantity * r.unit_cost) AS cost
          FROM resource_allocations a JOIN resources r ON r.resource_id = a.resource_id
         GROUP BY r.category ORDER BY cost DESC""")
    charts = {
        "health": {"labels": health_order, "values": [health.get(h, 0) for h in health_order]},
        "categories": {"labels": [c["category"] for c in categories],
                       "values": [float(c["cost"]) for c in categories]},
    }
    admin_notes = None
    if current_role() == ADMIN:
        admin_notes = db.query_one("""
            SELECT (SELECT COUNT(*) FROM users WHERE is_active = 0) AS pending,
                   (SELECT COUNT(*) FROM audit_log
                     WHERE table_name = 'users' AND details LIKE 'Password reset requested%%'
                       AND changed_at >= NOW() - INTERVAL 7 DAY) AS resets""")
    return render_template("dashboard.html", stats=stats, shelters=shelters, admin_notes=admin_notes,
                           disasters=disasters, charts=charts, map_data=map_data())


def map_data():
    """Epicentres and shelters with coordinates, for the Leaflet maps."""
    events = db.query("""
        SELECT d.disaster_id, d.title, d.disaster_type, d.magnitude, d.severity, d.status,
               d.started_at, l.latitude, l.longitude,
               CONCAT(l.province, IFNULL(CONCAT(' / ', l.district), '')) AS place,
               fn_victim_count(d.disaster_id, NULL) AS victims
          FROM disasters d JOIN locations l ON l.location_id = d.location_id
         WHERE l.latitude IS NOT NULL AND l.longitude IS NOT NULL
         ORDER BY d.started_at""")
    shelters = db.query("""
        SELECT s.shelter_id, s.name, s.capacity, s.current_occupancy, s.status,
               fn_shelter_occupancy_pct(s.shelter_id) AS pct, l.latitude, l.longitude,
               CONCAT(l.province, IFNULL(CONCAT(' / ', l.district), '')) AS place
          FROM shelters s JOIN locations l ON l.location_id = s.location_id
         WHERE l.latitude IS NOT NULL AND l.longitude IS NOT NULL""")

    def clean(row):
        out = {}
        for k, v in row.items():
            if isinstance(v, Decimal):
                v = float(v)
            elif isinstance(v, datetime):
                v = v.strftime("%Y-%m-%d %H:%M UTC")
            out[k] = v
        return out
    return {"events": [clean(r) for r in events], "shelters": [clean(r) for r in shelters]}


@app.route("/map")
@login_required
def map_view():
    return render_template("map.html", data=map_data())


# ---------------------------------------------------------------------
# My account: change own password
# ---------------------------------------------------------------------
@app.route("/account", methods=["GET", "POST"])
@login_required
def account():
    user = db.query_one("""SELECT u.user_id, u.username, u.full_name, u.email, u.phone, u.created_at,
                                  u.password_hash, r.role_name
                             FROM users u JOIN roles r ON r.role_id = u.role_id
                            WHERE u.user_id = %s""", (session["user_id"],))
    if not user:
        session.clear()
        return redirect(url_for("login"))
    if request.method == "POST":
        current = request.form.get("current_password", "")
        new = request.form.get("new_password", "")
        confirm = request.form.get("confirm_password", "")
        if not check_password_hash(user["password_hash"], current):
            flash("Your current password is not correct.", "danger")
        elif password_problem(new):
            flash(password_problem(new).replace("The password", "The new password"), "danger")
        elif new != confirm:
            flash("The two new passwords do not match.", "danger")
        elif new == current:
            flash("The new password must be different from the current one.", "danger")
        else:
            db.execute("UPDATE users SET password_hash = %s WHERE user_id = %s",
                       (generate_password_hash(new), user["user_id"]))
            flash("Your password has been changed.", "success")
            return redirect(url_for("account"))
    return render_template("account.html", user=user)


# ---------------------------------------------------------------------
# Health check (used by the cloud platform to see that the app is alive)
# ---------------------------------------------------------------------
@app.route("/health")
def health():
    try:
        db.query_one("SELECT 1 AS ok")
        return {"status": "ok", "database": "connected"}, 200
    except pymysql.MySQLError:
        return {"status": "error", "database": "unreachable"}, 503


# ---------------------------------------------------------------------
# Generic management screens: list / new / edit / delete
# ---------------------------------------------------------------------
@app.route("/manage/<key>")
@login_required
def list_records(key):
    entity = get_entity(key)
    require(entity, "view")
    rows = db.query(entity["list_sql"])
    return render_template("list.html", key=key, entity=entity, rows=rows)


@app.route("/manage/<key>/new", methods=["GET", "POST"])
@login_required
def new_record(key):
    entity = get_entity(key)
    require(entity, "create")
    record = None
    if request.method == "POST":
        values, errors = read_form(entity, is_new=True)
        record = values
        if not errors:
            try:
                if key == "victims":
                    ok, message = create_victim(values)
                elif key == "allocations":
                    ok, message = create_allocation(values)
                else:
                    cols = list(values)
                    sql = "INSERT INTO {} ({}) VALUES ({})".format(
                        entity["table"], ", ".join(f"`{c}`" for c in cols), ", ".join(["%s"] * len(cols)))
                    new_id = db.execute(sql, [values[c] for c in cols])
                    ok, message = True, f"{entity['singular']} created (ID {new_id})."
                if ok:
                    flash(message, "success")
                    return redirect(url_for("list_records", key=key))
                errors.append(message)
            except pymysql.MySQLError as e:
                errors.append(db_error_message(e))
        for e in errors:
            flash(e, "danger")
    return render_template("form.html", key=key, entity=entity, record=record,
                           options=load_options(entity), is_new=True)


def create_victim(values):
    """New victims are registered through the stored procedure sp_register_victim."""
    row = db.call_procedure_with_out(
        "CALL sp_register_victim(%s, %s, %s, %s, %s, %s, @vid, @msg)",
        [values["full_name"], values["age"], values["gender"], values["health_status"],
         values["disaster_id"], values["shelter_id"]],
        ["@vid AS victim_id", "@msg AS message"])
    message = (row or {}).get("message") or "ERROR: The database did not return a result. Please try again."
    return (row or {}).get("victim_id") is not None, message.replace("ERROR: ", "")


def create_allocation(values):
    """New allocations go through the stored procedure sp_allocate_resource."""
    row = db.call_procedure_with_out(
        "CALL sp_allocate_resource(%s, %s, %s, %s, %s, %s, @aid, @msg)",
        [values["resource_id"], values["disaster_id"], values["shelter_id"],
         values["quantity"], session["user_id"], values["notes"]],
        ["@aid AS allocation_id", "@msg AS message"])
    message = (row or {}).get("message") or "ERROR: The database did not return a result. Please try again."
    return (row or {}).get("allocation_id") is not None, message.replace("ERROR: ", "")


@app.route("/manage/<key>/<int:record_id>/edit", methods=["GET", "POST"])
@login_required
def edit_record(key, record_id):
    entity = get_entity(key)
    require(entity, "update")
    current = db.query_one(f"SELECT * FROM {entity['table']} WHERE {entity['pk']} = %s", (record_id,))
    if not current:
        flash(f"{entity['singular']} not found.", "warning")
        return redirect(url_for("list_records", key=key))
    record = current
    if request.method == "POST":
        values, errors = read_form(entity, is_new=False)
        record = {**current, **values}
        if key == "users" and record_id == session["user_id"]:
            if values.get("is_active") == 0:
                errors.append("You cannot disable your own account.")
            if values.get("role_id") != current["role_id"]:
                errors.append("You cannot change your own role.")
        if not errors:
            try:
                cols = list(values)
                sql = "UPDATE {} SET {} WHERE {} = %s".format(
                    entity["table"], ", ".join(f"`{c}` = %s" for c in cols), entity["pk"])
                db.execute(sql, [values[c] for c in cols] + [record_id])
                flash(f"{entity['singular']} {record_id} updated.", "success")
                return redirect(url_for("list_records", key=key))
            except pymysql.MySQLError as e:
                errors.append(db_error_message(e))
        for e in errors:
            flash(e, "danger")
    return render_template("form.html", key=key, entity=entity, record=record,
                           options=load_options(entity), is_new=False, record_id=record_id)


@app.route("/manage/<key>/<int:record_id>/delete", methods=["POST"])
@login_required
def delete_record(key, record_id):
    entity = get_entity(key)
    require(entity, "delete")
    if key == "users" and record_id == session["user_id"]:
        flash("You cannot delete your own account.", "danger")
        return redirect(url_for("list_records", key=key))
    try:
        with db.get_db().cursor() as cur:
            deleted = cur.execute(f"DELETE FROM {entity['table']} WHERE {entity['pk']} = %s", (record_id,))
        if deleted:
            flash(f"{entity['singular']} {record_id} deleted.", "success")
        else:
            flash(f"{entity['singular']} not found.", "warning")
    except pymysql.MySQLError as e:
        flash(db_error_message(e), "danger")
    return redirect(url_for("list_records", key=key))


# ---------------------------------------------------------------------
# Disaster summary + close (stored procedures sp_disaster_summary,
# sp_close_disaster) and victim transfer (sp_transfer_victim)
# ---------------------------------------------------------------------
@app.route("/disasters/<int:disaster_id>/summary")
@login_required
def disaster_summary(disaster_id):
    parts = db.call_procedure_result_sets("CALL sp_disaster_summary(%s)", [disaster_id])
    if not parts or not parts[0]:
        flash("Disaster not found.", "warning")
        return redirect(url_for("list_records", key="disasters"))
    return render_template("summary.html", info=parts[0][0],
                           by_health=parts[1] if len(parts) > 1 else [],
                           by_category=parts[2] if len(parts) > 2 else [])


@app.route("/disasters/<int:disaster_id>/close", methods=["POST"])
@roles_required(ADMIN, COORD)
def close_disaster(disaster_id):
    row = db.call_procedure_with_out("CALL sp_close_disaster(%s, @msg)", [disaster_id], ["@msg AS message"])
    message = (row or {}).get("message") or "ERROR: The database did not return a result. Please try again."
    flash(message.replace("ERROR: ", ""), "danger" if message.startswith("ERROR") else "success")
    return redirect(url_for("disaster_summary", disaster_id=disaster_id))


@app.route("/victims/<int:victim_id>/transfer", methods=["GET", "POST"])
@roles_required(ADMIN, COORD, FIELD)
def transfer_victim(victim_id):
    victim = db.query_one("""SELECT v.victim_id, v.full_name, v.health_status, v.shelter_id,
                                    IFNULL(s.name, 'No shelter') AS shelter
                               FROM victims v LEFT JOIN shelters s ON s.shelter_id = v.shelter_id
                              WHERE v.victim_id = %s""", (victim_id,))
    if not victim:
        flash("Victim not found.", "warning")
        return redirect(url_for("list_records", key="victims"))
    if request.method == "POST":
        try:
            new_shelter = int(request.form.get("shelter_id", ""))
        except ValueError:
            flash("Please choose a shelter.", "danger")
        else:
            row = db.call_procedure_with_out("CALL sp_transfer_victim(%s, %s, @msg)",
                                             [victim_id, new_shelter], ["@msg AS message"])
            message = (row or {}).get("message") or "ERROR: The database did not return a result. Please try again."
            if message.startswith("ERROR"):
                flash(message.replace("ERROR: ", ""), "danger")
            else:
                flash(message, "success")
                return redirect(url_for("list_records", key="victims"))
    shelters = db.query("""SELECT shelter_id, name, capacity, current_occupancy, status,
                                  fn_shelter_occupancy_pct(shelter_id) AS pct
                             FROM shelters WHERE shelter_id <> IFNULL(%s, 0) ORDER BY name""",
                        (victim["shelter_id"],))
    return render_template("transfer.html", victim=victim, shelters=shelters)


# ---------------------------------------------------------------------
# Management reports (the 8 queries from 04_queries.sql)
# ---------------------------------------------------------------------
REPORTS = [
    ("Victims of each disaster by health status",
     "LEFT JOIN · GROUP BY · COUNT · SUM(CASE)",
     """SELECT d.title AS disaster, COUNT(v.victim_id) AS total_victims,
               SUM(CASE WHEN v.health_status = 'Safe'     THEN 1 ELSE 0 END) AS safe,
               SUM(CASE WHEN v.health_status = 'Injured'  THEN 1 ELSE 0 END) AS injured,
               SUM(CASE WHEN v.health_status = 'Critical' THEN 1 ELSE 0 END) AS critical,
               SUM(CASE WHEN v.health_status = 'Missing'  THEN 1 ELSE 0 END) AS missing,
               SUM(CASE WHEN v.health_status = 'Deceased' THEN 1 ELSE 0 END) AS deceased
          FROM disasters d LEFT JOIN victims v ON v.disaster_id = d.disaster_id
         GROUP BY d.disaster_id, d.title ORDER BY total_victims DESC"""),
    ("Shelters at 85% capacity or more",
     "JOIN · calculated column · WHERE · ORDER BY",
     """SELECT s.name AS shelter,
               CONCAT(l.province, IFNULL(CONCAT(' / ', l.district), '')) AS location,
               s.capacity, s.current_occupancy, s.capacity - s.current_occupancy AS free_places,
               ROUND(s.current_occupancy * 100 / s.capacity, 1) AS occupancy_pct, s.status
          FROM shelters s JOIN locations l ON l.location_id = s.location_id
         WHERE s.current_occupancy * 100 / s.capacity >= 85 ORDER BY occupancy_pct DESC"""),
    ("Shelter capacity per province",
     "LEFT JOIN · GROUP BY · COUNT · SUM · AVG",
     """SELECT l.province, COUNT(s.shelter_id) AS shelters,
               IFNULL(SUM(s.capacity), 0) AS total_capacity,
               IFNULL(SUM(s.current_occupancy), 0) AS people_sheltered,
               ROUND(AVG(s.current_occupancy * 100 / s.capacity), 1) AS avg_occupancy_pct
          FROM locations l LEFT JOIN shelters s ON s.location_id = l.location_id
         GROUP BY l.province ORDER BY people_sheltered DESC"""),
    ("Aid cost per disaster and category (USD)",
     "3-table JOIN · GROUP BY 2 columns · SUM",
     """SELECT d.title AS disaster, r.category, SUM(a.quantity) AS items_sent,
               SUM(a.quantity * r.unit_cost) AS total_cost_usd
          FROM resource_allocations a
          JOIN resources r ON r.resource_id = a.resource_id
          JOIN disasters d ON d.disaster_id = a.disaster_id
         GROUP BY d.disaster_id, d.title, r.category ORDER BY d.disaster_id, total_cost_usd DESC"""),
    ("Top 5 resources by quantity sent",
     "JOIN · GROUP BY · subquery in SELECT · LIMIT",
     """SELECT r.name AS resource, r.unit, SUM(a.quantity) AS quantity_sent,
               ROUND(SUM(a.quantity) * 100 / (SELECT SUM(quantity) FROM resource_allocations), 1) AS pct_of_all_items,
               r.quantity_available AS stock_left
          FROM resources r JOIN resource_allocations a ON a.resource_id = r.resource_id
         GROUP BY r.resource_id, r.name, r.unit, r.quantity_available
         ORDER BY quantity_sent DESC LIMIT 5"""),
    ("Shelters that received above-average aid value",
     "JOIN · GROUP BY · HAVING with nested subquery · AVG",
     """SELECT s.name AS shelter, COUNT(a.allocation_id) AS deliveries,
               SUM(a.quantity * r.unit_cost) AS aid_value_usd
          FROM shelters s
          JOIN resource_allocations a ON a.shelter_id = s.shelter_id
          JOIN resources r ON r.resource_id = a.resource_id
         GROUP BY s.shelter_id, s.name
        HAVING SUM(a.quantity * r.unit_cost) >
               (SELECT AVG(shelter_total)
                  FROM (SELECT SUM(a2.quantity * r2.unit_cost) AS shelter_total
                          FROM resource_allocations a2
                          JOIN resources r2 ON r2.resource_id = a2.resource_id
                         WHERE a2.shelter_id IS NOT NULL
                         GROUP BY a2.shelter_id) AS per_shelter)
         ORDER BY aid_value_usd DESC"""),
    ("Allocations made by each staff member",
     "3-table JOIN · GROUP BY · COUNT · SUM · MIN · MAX",
     """SELECT u.full_name AS staff_member, ro.role_name AS role,
               COUNT(a.allocation_id) AS allocations, SUM(a.quantity * r.unit_cost) AS value_usd,
               MIN(a.allocated_at) AS first_allocation, MAX(a.allocated_at) AS last_allocation
          FROM users u
          JOIN roles ro ON ro.role_id = u.role_id
          JOIN resource_allocations a ON a.allocated_by = u.user_id
          JOIN resources r ON r.resource_id = a.resource_id
         GROUP BY u.user_id, u.full_name, ro.role_name ORDER BY value_usd DESC"""),
    ("People not in any shelter, open disasters (follow-up list)",
     "JOIN · subquery with IN · DATEDIFF",
     """SELECT v.victim_id, v.full_name, v.age, v.health_status, d.title AS disaster,
               DATEDIFF(v.registered_at, d.started_at) AS days_after_event
          FROM victims v JOIN disasters d ON d.disaster_id = v.disaster_id
         WHERE v.shelter_id IS NULL
           AND v.health_status IN ('Critical', 'Missing', 'Deceased')
           AND v.disaster_id IN (SELECT disaster_id FROM disasters WHERE status <> 'Resolved')
         ORDER BY FIELD(v.health_status, 'Critical', 'Missing', 'Deceased'), v.victim_id"""),
]


@app.route("/reports")
@login_required
def reports():
    results = []
    for number, (title, technique, sql) in enumerate(REPORTS, start=1):
        rows = db.query(sql)
        # Q8 lists personal data: hide it from the read-only Viewer role
        if number == 8 and current_role() not in STAFF:
            rows = None
        results.append(dict(number=number, title=title, technique=technique, sql=sql, rows=rows))
    return render_template("reports.html", results=results)


@app.route("/audit")
@roles_required(ADMIN, COORD)
def audit_log():
    rows = db.query("SELECT log_id, changed_at, table_name, action, record_id, details "
                    "FROM audit_log ORDER BY log_id DESC LIMIT 300")
    return render_template("audit.html", rows=rows)


# ---------------------------------------------------------------------
# Error pages
# ---------------------------------------------------------------------
@app.errorhandler(400)
@app.errorhandler(403)
@app.errorhandler(404)
def http_error(error):
    messages = {400: "Bad request", 403: "You do not have permission to open this page.",
                404: "Page not found."}
    detail = getattr(error, "description", "") if error.code == 400 else messages.get(error.code)
    return render_template("error.html", code=error.code, message=detail), error.code


CONNECTION_ERRORS = {1045, 1049, 2002, 2003, 2005, 2006, 2013}


@app.errorhandler(pymysql.MySQLError)
def database_error(error):
    app.logger.error("Database error: %s", error)
    code = error.args[0] if error.args else None
    if code in CONNECTION_ERRORS:
        message = ("Cannot connect to the database. Check that MySQL is running and that the "
                   "settings in the .env file (host, port, user, password, database) are correct.")
        return render_template("error.html", code=503, message=message), 503
    return render_template("error.html", code=500, message=db_error_message(error)), 500


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=int(os.getenv("PORT", "5000")),
            debug=os.getenv("FLASK_DEBUG") == "1")
