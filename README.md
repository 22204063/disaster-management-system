# Disaster Management System

**CMPE344 – Database Management Systems and Programming II · Cyprus International University · Fall 2026-2027**
Instructor: Prof. Dr. Melike Şah Direkoğlu

A database and web application for managing the response to the **6 February 2023 Kahramanmaraş earthquakes** in Türkiye: disasters, affected locations, shelters, victims, relief resources and their allocation, with role-based users.

*Live application:* [Disaster Management System — Railway](https://disaster-management-system-production-dabf50fd.up.railway.app)
---
#TEAM 

| # | Name | Student No. | Responsibility |
|---|------|-------------|----------------|
| 1 | Hafiza Alizada | 22204063 | Database design: ERD, relational schema (DDL), sample data (DML) |
| 2 | Aitegin Shabaeva | 22301356 | PL/SQL: functions, procedures, triggers |
| 3 | Alexandra Mwemena | 22317222 | SQL management queries |
| 4 | Sanaulhaq Maiwand | 22205610 | GUI application (Python) and database connection |
| 5 | Kamila Kabylbek | 22305410 | Cloud deployment (Railway) and GitHub documentation |

---

## Technology stack

| Layer | Technology |
|-------|-----------|
| Database engine | **MySQL 8+** (DDL, DML, PL/SQL, queries) |
| Cloud database and hosting | **Railway** (MySQL service + web service) |
| Database management | **MySQL Workbench** |
| Login and roles | `users` / `roles` tables + application login with hashed passwords |
| Application | **Python Flask** with PyMySQL |
| Code sharing | **Git and GitHub** |

---

## Member 1 — what was done and with which tools

| Work | Tool | Why |
|------|------|-----|
| Case study and real data (USGS earthquake catalogue, ReliefWeb) | Web sources | Real, verifiable events; victims kept fictional for privacy |
| ER diagram (`erd.dbml`, `ERD.png`) | **dbdiagram.io** (DBML) | Clear diagram with keys, types and relationships; editable by the whole team |
| Schema with constraints (`01_schema.sql`) | **MySQL Server** (26.10, compatible with 8.0+), **VS Code** | 9 tables, primary/foreign keys, CHECK, UNIQUE, ENUM, DEFAULT |
| Sample data (`02_sample_data.sql`) | MySQL, VS Code | 5 real events, 11 provinces, 12 shelters, 30 victims, 6 users, 12 resources, 22 allocations |
| Password hashes for demo users | Python **Werkzeug** (`generate_password_hash`, scrypt) | Passwords are never stored as plain text |
| Testing the scripts | **mysql command-line client**, **MySQL Workbench** | Scripts run without errors and can be run again safely |
| Repository, README, `.gitignore`, team invitations | **Git**, **GitHub** | Shared code; private files (`.env`) never uploaded |

---

## What the other members do next

| Member | Builds | Tools | Pushes | Deadline |
|--------|--------|-------|--------|----------|
| 2 | `database/03_plsql.sql`: at least 5 PL/SQL blocks — functions (e.g. shelter occupancy %), procedures (register victim, allocate resource, disaster summary…), triggers (shelter occupancy, warehouse stock, audit log) | MySQL Server, Workbench | `03_plsql.sql`, `docs/plsql_outputs/`, report section | 13 Dec |
| 3 | `database/04_queries.sql`: 7 management queries using JOIN, subqueries, GROUP BY, HAVING, ORDER BY, SUM, AVG, COUNT | MySQL Server, Workbench | `04_queries.sql`, `docs/query_outputs/`, report section | 13 Dec |
| 4 | `app/`: Python web application with login, at least 3 user roles, at least 5 screens (insert, update, delete, view), database connection code; uses Member 2's procedures and Member 3's queries | Python, Flask, PyMySQL, HTML/CSS, VS Code | `app/`, `docs/screenshots/`, report section | 16 Dec |
| 5 | Cloud deployment: Railway project with MySQL (load `01 → 02 → 03`) and the web app from GitHub; invite all members; deployment documentation and live link in this README | Railway, MySQL client, GitHub | README update, `docs/screenshots/deployment/`, report section | 17 Dec |

**Agreements:** keep table and column names as in `01_schema.sql`; the app's main file is `app/app.py` with the Flask object `app`, libraries in `app/requirements.txt` (incl. `gunicorn`), database settings from `DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`; never commit `.env` or passwords. Member 1 combines the report (due **20 December**) and makes the repository public.

---

## Repository structure

```
disaster-management-system/
├── README.md
├── .gitignore                 keeps private files (passwords, venv) out of GitHub
├── database/
│   ├── 01_schema.sql          DDL: database, 9 tables, keys, constraints, defaults   (Member 1)
│   ├── 02_sample_data.sql     DML: real earthquake data + sample records             (Member 1)
│   ├── erd.dbml               ER diagram source (dbdiagram.io)                       (Member 1)
│   ├── ERD.png                ER diagram image                                       (Member 1)
│   ├── 03_plsql.sql           functions, procedures, triggers                        (Member 2)
│   └── 04_queries.sql         management queries                                     (Member 3)
├── app/                       GUI application                                        (Member 4)
└── docs/                      report sections, outputs, screenshots                  (all)
```

---

## ER diagram

![ER Diagram](database/ERD.png)

Made with [dbdiagram.io](https://dbdiagram.io) from `database/erd.dbml`.

---

## Tables

| Table | Purpose | Primary key | Foreign keys |
|-------|---------|-------------|--------------|
| `roles` | User groups: Admin, Coordinator, Field Staff, Viewer | `role_id` | – |
| `users` | Staff accounts (passwords stored as secure hashes) | `user_id` | `role_id` → roles |
| `locations` | Country / province / district with coordinates | `location_id` | – |
| `disasters` | Earthquakes, aftershocks, floods (magnitude, depth, USGS ID) | `disaster_id` | `location_id` → locations, `reported_by` → users |
| `shelters` | Emergency shelters with capacity and occupancy | `shelter_id` | `location_id` → locations |
| `victims` | Affected people and their health status | `victim_id` | `disaster_id` → disasters, `shelter_id` → shelters |
| `resources` | Relief stock in the warehouse | `resource_id` | – |
| `resource_allocations` | Which resource was sent where, how much, by whom | `allocation_id` | `resource_id` → resources, `disaster_id` → disasters, `shelter_id` → shelters, `allocated_by` → users |
| `audit_log` | Change history (to be filled by triggers) | `log_id` | – |

### Constraints and default values

| Rule | Where |
|------|-------|
| Unique usernames, emails, shelter names, resource names, USGS event IDs | `UNIQUE` constraints |
| Magnitude between 0 and 10, depth not negative, end time not before start time | `CHECK` on `disasters` |
| Occupancy between 0 and capacity, capacity greater than 0 | `CHECK` on `shelters` |
| Age between 0 and 120 | `CHECK` on `victims` |
| Stock and unit cost not negative, allocated quantity greater than 0 | `CHECK` on `resources`, `resource_allocations` |
| Latitude −90…90, longitude −180…180 | `CHECK` on `locations` |
| Fixed lists of values (type, severity, status, health status, category…) | `ENUM` columns |
| Defaults: country `Türkiye`, severity `Medium`, status `Active` / `Open`, health `Safe`, timestamps `CURRENT_TIMESTAMP` | `DEFAULT` values |
| A role or location in use cannot be deleted; deleting a shelter or user keeps the history | `ON DELETE RESTRICT` / `SET NULL` |

---

## Set up the database (Windows)

1. Install **MySQL Server** and **MySQL Workbench** from <https://dev.mysql.com/downloads/installer/> and remember the root password.
2. Download this repository (**Code → Download ZIP**, or clone it).
3. Open the `database` folder, click the address bar, type `cmd`, press **Enter**, and run in this order (replace the version in the path with yours — see `C:\Program Files\MySQL\`):

```
"C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -u root -p --default-character-set=utf8mb4 < 01_schema.sql
"C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -u root -p --default-character-set=utf8mb4 < 02_sample_data.sql
```

Expected: `01_schema.sql` lists **9 tables**; `02_sample_data.sql` prints roles 4, users 6, locations 15, disasters 5, shelters 12, victims 30, resources 12, resource_allocations 22, audit_log 0.
Running `01_schema.sql` again empties the tables, so run `02_sample_data.sql` again afterwards.

---

## Data sources and assumptions

- **Earthquakes:** USGS Earthquake Catalog — event IDs in `disasters.source_ref` (us6000jllz, us6000jlm1, us6000jlqa, us6000jqcn). Times in UTC as published by USGS. USGS reports the main shocks as Mw 7.8 and 7.5; AFAD (Türkiye) reported 7.7 and 7.6.
- **Floods (15 March 2023):** ReliefWeb FL-2023-000040-TUR.
- **Provinces:** the 11 officially affected provinces; epicentre coordinates from USGS, province centres approximate.
- **Fictional data:** victims and shelter names are fictional to protect privacy; occupancy and stock levels are simulated.
- **User accounts** carry the team's names with demo passwords: `hafiza.alizada` (Admin, `Admin@2026`), `maiwand` and `kamila` (Coordinator, `Coord@2026`), `aitegin` and `alexandra` (Field Staff, `Field@2026`), `viewer.ngo` (Viewer, `Viewer@2026`). Passwords are stored as scrypt hashes (Python `werkzeug.security`).
- `02_sample_data.sql` sets the session variable `@dms_seeding = 1` while loading, so triggers added later can skip their automatic actions during the initial load.

---

## Team rules

1. Do **not** change table or column names without telling the database owner (Member 1).
2. Each member commits their **own** work from their **own** GitHub account.
3. Never commit real passwords (`.env` is ignored by `.gitignore`).


## Member 5 — Cloud Deployment and GitHub Documentation

*Kamila Kabylbek — 22305410*

### Railway Deployment

The Disaster Management System was deployed on Railway using a Python Flask web service connected to a cloud-hosted MySQL database.

- Created and configured the Railway production environment.
- Provisioned the MySQL database service and persistent storage.
- Imported the database schema, sample data, stored functions, procedures and triggers.
- Executed SQL management queries to verify database connectivity.
- Connected the GitHub repository to Railway.
- Configured database environment variables securely.
- Deployed the web application and verified access through its public URL.
- Prepared deployment and application testing documentation.

### Deployment Architecture

GitHub → Railway (Python Flask application) → MySQL database

![Railway Architecture](docs/screenshots/01_railway_architecture.png)

![Successful Deployment](docs/screenshots/02_railway_deployment_success.png)

### Application Testing

| Test | Result |
|---|---|
| Admin login and dashboard | Passed |
| Coordinator login and dashboard | Passed |
| Field Staff login and dashboard | Passed |
| Viewer login and dashboard | Passed |
| Viewer interface restrictions | Verified |
| Create disaster record | Passed |
| Update disaster record | Passed |
| Delete disaster record | Tested |
| Cloud database connectivity | Passed |

### Testing and Deployment Evidence

- [Admin Dashboard](docs/screenshots/03_admin_dashboard.png)
- [Coordinator Dashboard](docs/screenshots/04_coordinator_dashboard.png)
- [Field Staff Dashboard](docs/screenshots/05_field_staff_dashboard.png)
- [Viewer Dashboard](docs/screenshots/06_viewer_dashboard.png)
- [Viewer Permissions](docs/screenshots/07_viewer_permissions.png)
- [CRUD — Insert](docs/screenshots/08_crud_insert.png)
- [CRUD — Update](docs/screenshots/09_crud_update.png)
- [CRUD — Delete](docs/screenshots/10_crud_delete.png)
- [Railway MySQL Database](docs/screenshots/11_railway_mysql_database.png)
- [Environment Variables](docs/screenshots/12_railway_environment_variables.png)
- [Application Login Page](docs/screenshots/13_application_login_page.png)

### Live Application

[Open Disaster Management System](https://disaster-management-system-production-dabf50fd.up.railway.app)
