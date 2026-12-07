# Disaster Management System

**CMPE344 – Database Management Systems and Programming II · Cyprus International University · Fall 2026-2027**
Instructor: Prof. Dr. Melike Şah Direkoğlu

A database and web application for managing the response to the **6 February 2023 Kahramanmaraş earthquakes** in Türkiye: disasters, affected locations, shelters, victims, relief resources and their allocation, with role-based user access.

**Live application:** _link added after deployment (Railway)_

---

## Team

| # | Name | Student No. | Responsibility |
|---|------|-------------|----------------|
| 1 | _Name_ | _Number_ | Project lead · database design (ERD, DDL, DML) · application code |
| 2 | _Name_ | _Number_ | PL/SQL testing, outputs and documentation |
| 3 | _Name_ | _Number_ | SQL management queries: outputs and analysis |
| 4 | _Name_ | _Number_ | Application testing, screenshots and user guide |
| 5 | _Name_ | _Number_ | Cloud deployment (Railway) and GitHub documentation |

---

## Technologies

| Layer | Technology | Why |
|-------|-----------|-----|
| Database | **MySQL 8+** | Relational DBMS with procedures, functions and triggers |
| Cloud | **Railway** | Hosts the MySQL database and the web app online |
| Back end | **Python 3 · Flask · PyMySQL** | Web application and database connection |
| Front end | **HTML · CSS · JavaScript**, Chart.js, Leaflet | Responsive interface, charts and live map (libraries included locally) |
| Security | Werkzeug (scrypt), CSRF tokens, parameterised SQL | Hashed passwords, protected forms, no SQL injection |
| Server | Gunicorn | Production web server on Railway |
| Design | dbdiagram.io (DBML) | ER diagram |

---

## Repository structure

```
disaster-management-system/
├── README.md
├── .gitignore                 keeps private files (.env, venv) out of GitHub
├── database/
│   ├── 01_schema.sql          DDL: database, 9 tables, keys, constraints, defaults
│   ├── 02_sample_data.sql     DML: real earthquake data + fictional people
│   ├── 03_plsql.sql           3 functions, 5 procedures, 11 triggers
│   ├── 03_test_plsql.sql      runs every stored program once (outputs)
│   ├── 04_queries.sql         8 management queries
│   ├── erd.dbml               ER diagram source (dbdiagram.io)
│   └── ERD.png                ER diagram image
├── app/                       Python Flask web application
│   ├── app.py                 routes, login, roles, screens, reports, map
│   ├── db.py                  database connection code (PyMySQL)
│   ├── init_db.py             one-command database installer (local or Railway)
│   ├── requirements.txt       Python libraries
│   ├── Procfile, .python-version   deployment settings
│   ├── .env.example           template for private settings
│   ├── templates/             HTML pages (Jinja2)
│   └── static/                style.css, app.js, maps.js, vendor libraries
└── docs/
    ├── report/                report sections
    ├── screenshots/           application screenshots
    ├── plsql_outputs/         PL/SQL test outputs
    └── query_outputs/         query results
```

---

## Database design

![ER Diagram](database/ERD.png)

| Table | Purpose | Primary key | Foreign keys |
|-------|---------|-------------|--------------|
| `roles` | User groups: Admin, Coordinator, Field Staff, Viewer | `role_id` | – |
| `users` | Login accounts (passwords stored as hashes) | `user_id` | `role_id` → roles |
| `locations` | Country / province / district with coordinates | `location_id` | – |
| `disasters` | Earthquakes, aftershocks, floods (magnitude, depth, USGS ID) | `disaster_id` | `location_id` → locations, `reported_by` → users |
| `shelters` | Emergency shelters with capacity and occupancy | `shelter_id` | `location_id` → locations |
| `victims` | Affected people and their health status | `victim_id` | `disaster_id` → disasters, `shelter_id` → shelters |
| `resources` | Relief stock in the warehouse | `resource_id` | – |
| `resource_allocations` | Which resource was sent where, how much, by whom | `allocation_id` | `resource_id` → resources, `disaster_id` → disasters, `shelter_id` → shelters, `allocated_by` → users |
| `audit_log` | Change history written by triggers | `log_id` | – |

**Constraints:** `UNIQUE` (usernames, emails, shelter and resource names, USGS IDs), `CHECK` (magnitude 0–10, depth ≥ 0, end ≥ start, occupancy 0…capacity, age 0–120, stock ≥ 0, quantity > 0, latitude/longitude ranges), `ENUM` value lists, `DEFAULT` values, and `ON DELETE RESTRICT / SET NULL` rules.

### Stored programs (`03_plsql.sql`)

| Type | Name | Purpose |
|------|------|---------|
| Function | `fn_shelter_occupancy_pct` | Occupancy percentage of a shelter |
| Function | `fn_disaster_total_cost` | Total value of aid sent to a disaster |
| Function | `fn_victim_count` | Victims of a disaster (optionally by health status) |
| Procedure | `sp_register_victim` | Registers a victim; returns a clear message if the shelter is full or closed |
| Procedure | `sp_transfer_victim` | Moves a victim to another shelter |
| Procedure | `sp_allocate_resource` | Sends relief items; refuses if stock is too low |
| Procedure | `sp_disaster_summary` | Management summary of one disaster (3 result sets) |
| Procedure | `sp_close_disaster` | Marks a disaster as Resolved |
| Triggers (11) | `trg_victims_*`, `trg_alloc_*`, `trg_disasters_after_update` | Keep shelter occupancy and warehouse stock correct, block invalid actions, write the audit log |

### Management queries (`04_queries.sql`)

| # | Query | Techniques |
|---|-------|-----------|
| Q1 | Victims of each disaster by health status | LEFT JOIN, GROUP BY, COUNT, SUM(CASE) |
| Q2 | Shelters at 85% capacity or more | JOIN, calculated column, WHERE, ORDER BY |
| Q3 | Shelter capacity per province | LEFT JOIN, GROUP BY, COUNT, SUM, AVG |
| Q4 | Aid cost per disaster and category | 3-table JOIN, GROUP BY on 2 columns, SUM |
| Q5 | Top 5 resources by quantity sent | subquery in SELECT, LIMIT |
| Q6 | Shelters that received above-average aid value | HAVING with nested subquery, AVG |
| Q7 | Allocations made by each staff member | 3-table JOIN, COUNT, SUM, MIN, MAX |
| Q8 | People not in any shelter, open disasters | subquery with IN, DATEDIFF |

---

## Web application

- **Sign-in** with hashed passwords and **4 roles** with different rights; every user can change their own password
- **Dashboard** with live statistics, charts and a map of epicentres and shelters
- **Live map** (Leaflet) of the epicentres (sized by magnitude) and shelters (coloured by occupancy)
- **7 management screens** (add / edit / delete / search / sort / export to CSV): Disasters, Shelters, Victims, Allocations, Resources, Locations, Users
- Uses the stored programs: victims are registered and moved, and relief is allocated, through the procedures; the triggers' messages are shown on screen (e.g. *"This shelter is full"*)
- **Disaster summary** page (procedure `sp_disaster_summary`) with **Close disaster** (`sp_close_disaster`)
- **Reports** page with the 8 management queries, CSV export and print
- **Audit log** written by the triggers
- Light and dark theme, works on phones, confirmation before deleting, friendly error pages

| Screen | Admin | Coordinator | Field Staff | Viewer |
|--------|:-----:|:-----------:|:-----------:|:------:|
| Users | ✏️ | – | – | – |
| Disasters, Locations, Resources, Allocations | ✏️ | ✏️ | 👁 | 👁 |
| Shelters | ✏️ | ✏️ | edit only | 👁 |
| Victims | ✏️ | ✏️ | add / edit / move | – |
| Dashboard, Live map, Reports | ✅ | ✅ | ✅ | ✅ (no personal data) |
| Audit log | ✅ | ✅ | – | – |

✏️ add, edit, delete · 👁 view only

### Demo accounts

| Username | Password | Role |
|----------|----------|------|
| `hafiza.alizada` | `Admin@2026` | Admin |
| `maiwand` | `Coord@2026` | Coordinator |
| `kamila` | `Coord@2026` | Coordinator |
| `aitegin` | `Field@2026` | Field Staff |
| `alexandra` | `Field@2026` | Field Staff |
| `viewer.ngo` | `Viewer@2026` | Viewer |

---

## Run it on your computer (Windows)

**Requirements:** MySQL Server 8+ and Python 3.10+.

Open the `app` folder, click the address bar, type `cmd`, press **Enter**, then run one by one:

```
python -m venv venv
venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
notepad .env
```
In Notepad set `DB_PASSWORD=` to your MySQL root password, save and close. Then create the database and start the app:

```
python init_db.py
python app.py
```
`init_db.py` asks you to type `YES`, then runs `01_schema.sql`, `02_sample_data.sql` and `03_plsql.sql` and checks the result (9 tables, 8 functions/procedures, 11 triggers).
Open **http://127.0.0.1:5000** and sign in with a demo account. Stop the app with **Ctrl + C**.

The SQL files can also be run with the MySQL command-line client, in the order 01 → 02 → 03:
```
"C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -u root -p --default-character-set=utf8mb4 < 01_schema.sql
```

---

## Deployment (Railway)

The database and the app run on one Railway project: a **MySQL** service and a **web service** built from this repository with **Root Directory** `/app` and the start command
`gunicorn app:app --bind 0.0.0.0:$PORT --workers 2 --timeout 60`.
The web service reads the database settings from Railway reference variables (`${{MySQL.MYSQLHOST}}` …), `DB_NAME=disaster_management` and a `SECRET_KEY`. Health check: `/health`.

---

## Data sources and assumptions

- **Earthquakes:** USGS Earthquake Catalog — event IDs in `disasters.source_ref` (us6000jllz, us6000jlm1, us6000jlqa, us6000jqcn). Times are UTC as published by USGS. USGS reports the main shocks as Mw 7.8 and 7.5; AFAD (Türkiye) reported 7.7 and 7.6.
- **Floods (15 March 2023):** ReliefWeb FL-2023-000040-TUR.
- **Provinces:** the 11 officially affected provinces; epicentre coordinates from USGS, province centres approximate.
- **Fictional data:** all victims and shelter names are fictional to protect privacy; occupancy and stock levels are simulated. User accounts carry the project team's names with demo passwords.
- **Map tiles:** © OpenStreetMap contributors, © CARTO. Chart.js and Leaflet are MIT-licensed (licences in `app/static/vendor`).

---

## Team rules

1. Do **not** change table or column names without telling the database owner (Member 1).
2. Each member commits their **own** work from their **own** GitHub account.
3. Never commit real passwords (`.env` is ignored by `.gitignore`).
