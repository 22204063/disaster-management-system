# Disaster Management System

**CMPE344 – Database Management Systems and Programming II · Cyprus International University · Fall 2026-2027**
Instructor: Prof. Dr. Melike Şah Direkoğlu

A database and web application for managing the response to the **6 February 2023 Kahramanmaraş earthquakes** in Türkiye: disasters, affected locations, shelters, victims, relief resources and their allocation, with role-based users.

**Live application:** _link added after deployment (Railway)_

---

## Team

| # | Name | Student No. | Responsibility |
|---|------|-------------|----------------|
| 1 | Hafiza Alizada | _Number_ | Database design: ERD, relational schema (DDL), sample data (DML) |
| 2 | _Name_ | _Number_ | PL/SQL: functions, procedures, triggers |
| 3 | _Name_ | _Number_ | SQL management queries |
| 4 | _Name_ | _Number_ | GUI application (Python) and database connection |
| 5 | _Name_ | _Number_ | Cloud deployment (Railway) and GitHub documentation |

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
