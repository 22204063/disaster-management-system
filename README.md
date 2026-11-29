# Disaster Management System

**CMPE344 – Database Management Systems and Programming II · Cyprus International University · Fall 2026-2027**
Instructor: Prof. Dr. Melike Şah Direkoğlu

A database for managing the response to the **6 February 2023 Kahramanmaraş earthquakes** in Türkiye: disasters, affected locations, shelters, victims, relief resources and their allocation, with role-based users.

---

## Team

| # | Name | Student No. | Responsibility |
|---|------|-------------|----------------|
| 1 | _Name_ | _Number_ | Database design: ERD, DDL, sample data (DML), SQL queries |
| 2 | _Name_ | _Number_ | _To be added_ |
| 3 | _Name_ | _Number_ | _To be added_ |
| 4 | _Name_ | _Number_ | _To be added_ |
| 5 | _Name_ | _Number_ | _To be added_ |

---

## Repository structure

```
disaster-management-system/
├── README.md                ← you are here
├── .gitignore               ← keeps private files (passwords, venv) out of GitHub
└── database/
    ├── 01_schema.sql        ← DDL: creates the database and 9 tables (keys, constraints, defaults)
    ├── 02_sample_data.sql   ← DML: real earthquake data + fictional people
    ├── 04_queries.sql       ← 8 management queries (statistics, read-only)
    ├── erd.dbml             ← ER diagram source (dbdiagram.io)
    └── ERD.png              ← ER diagram image
```

---

## ER diagram

![ER Diagram](database/ERD.png)

The diagram was made with [dbdiagram.io](https://dbdiagram.io) from `database/erd.dbml`.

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
| `audit_log` | Change history | `log_id` | – |

### Constraints and default values (examples)

| Rule | Where |
|------|-------|
| Unique usernames, emails, shelter names, resource names, USGS event IDs | `UNIQUE` constraints |
| Magnitude between 0 and 10, depth not negative | `CHECK` on `disasters` |
| End time not before start time | `CHECK` on `disasters` |
| Occupancy between 0 and capacity, capacity greater than 0 | `CHECK` on `shelters` |
| Age between 0 and 120 | `CHECK` on `victims` |
| Stock and unit cost not negative, allocated quantity greater than 0 | `CHECK` on `resources`, `resource_allocations` |
| Latitude −90…90, longitude −180…180 | `CHECK` on `locations` |
| Fixed lists of values (type, severity, status, health status, category…) | `ENUM` columns |
| Defaults: country `Türkiye`, severity `Medium`, status `Active` / `Open`, health `Safe`, timestamps `CURRENT_TIMESTAMP` | `DEFAULT` values |
| A role or location in use cannot be deleted; deleting a shelter or user keeps the history (`SET NULL`) | `ON DELETE RESTRICT` / `SET NULL` |

---

## Set up the database (Windows)

### 1. Install MySQL
Install **MySQL Server** and **MySQL Workbench** from <https://dev.mysql.com/downloads/installer/>. Remember the **root password** you choose.

### 2. Get the files
On this GitHub page click **Code → Download ZIP** and extract it, or clone the repository.

### 3. Create the tables and load the data
Open the `database` folder, click the address bar, type `cmd` and press **Enter**. Then run, **in this order** (replace the MySQL version in the path if yours is different; look in `C:\Program Files\MySQL\`):

```
"C:\Program Files\MySQL\MySQL Server 26.10\bin\mysql.exe" -u root -p --default-character-set=utf8mb4 < 01_schema.sql
"C:\Program Files\MySQL\MySQL Server 26.10\bin\mysql.exe" -u root -p --default-character-set=utf8mb4 < 02_sample_data.sql
```

Expected results:
- `01_schema.sql` → lists **9 tables**
- `02_sample_data.sql` → row counts: roles 4, users 7, locations 15, disasters 5, shelters 12, victims 30, resources 12, resource_allocations 22, audit_log 0

> If you run `01_schema.sql` again, it empties the tables, so run `02_sample_data.sql` again afterwards.

### 4. Run the management queries
```
"C:\Program Files\MySQL\MySQL Server 26.10\bin\mysql.exe" -u root -p --default-character-set=utf8mb4 -t < 04_queries.sql
```
Read-only: shows 8 statistical reports and changes nothing.

| # | Query | Techniques |
|---|-------|-----------|
| Q1 | Victims of each disaster by health status | LEFT JOIN, GROUP BY, COUNT, SUM(CASE) |
| Q2 | Shelters at 85% capacity or more | JOIN, calculated column, WHERE, ORDER BY |
| Q3 | Shelter capacity per province | LEFT JOIN, GROUP BY, COUNT, SUM, AVG |
| Q4 | Aid cost per disaster and category | 3-table JOIN, GROUP BY on 2 columns, SUM |
| Q5 | Top 5 resources by quantity sent | subquery in SELECT, LIMIT |
| Q6 | Shelters that received above-average aid value | HAVING with nested subquery, AVG |
| Q7 | Allocations made by each staff member | 3-table JOIN, COUNT, SUM, MIN, MAX |
| Q8 | People not in any shelter, for open disasters | subquery with IN, DATEDIFF |

---

## Data sources and assumptions

- **Earthquakes:** USGS Earthquake Catalog. Event IDs are stored in `disasters.source_ref` (us6000jllz, us6000jlm1, us6000jlqa, us6000jqcn). Times are in UTC, as published by USGS. USGS reports the two main shocks as Mw 7.8 and 7.5; AFAD (Türkiye) reported 7.7 and 7.6.
- **Floods (15 March 2023):** ReliefWeb, FL-2023-000040-TUR.
- **Provinces:** the 11 officially affected provinces. Epicentre coordinates are from USGS; province-centre coordinates are approximate.
- **Fictional data:** all victims, user accounts and shelter names are fictional, to protect personal privacy. Shelter occupancy and stock levels are simulated.
- **Demo accounts** in the `users` table: `admin`, `coord.ayse`, `coord.mehmet`, `field.ali`, `field.zeynep`, `field.emre`, `viewer.ngo` (for testing only).

---

## Team rules

1. Do **not** change table or column names without telling the database owner (Member 1). Other members' work depends on them.
2. Each member commits their **own** work from their **own** GitHub account.
3. Never commit real passwords (for example your MySQL root password).
