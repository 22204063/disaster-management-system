-- =====================================================================
--  DISASTER MANAGEMENT SYSTEM  -  CMPE344 Term Project
--  File   : 04_queries.sql   (STEP 4 - MANAGEMENT QUERIES)
--  DBMS   : MySQL 8.0+
--  8 queries that retrieve statistics to help management.
--  Techniques: JOIN (inner, left, multi-table), subqueries (in WHERE,
--  SELECT and HAVING), GROUP BY, HAVING, ORDER BY, SUM, AVG, COUNT,
--  MAX/MIN, CASE, date functions.
--  Read-only: running this file does not change any data.
-- =====================================================================

SET NAMES utf8mb4;
USE disaster_management;

-- ---------------------------------------------------------------------
-- Q1. Victims of each disaster by health status
--     Techniques: JOIN, GROUP BY, COUNT, SUM(CASE ...), ORDER BY
--     Use: shows management where casualties are concentrated
-- ---------------------------------------------------------------------
SELECT '=== Q1: Victims of each disaster by health status ===' AS query;
SELECT d.title                                             AS disaster,
       COUNT(v.victim_id)                                  AS total_victims,
       SUM(CASE WHEN v.health_status = 'Safe'     THEN 1 ELSE 0 END) AS safe,
       SUM(CASE WHEN v.health_status = 'Injured'  THEN 1 ELSE 0 END) AS injured,
       SUM(CASE WHEN v.health_status = 'Critical' THEN 1 ELSE 0 END) AS critical,
       SUM(CASE WHEN v.health_status = 'Missing'  THEN 1 ELSE 0 END) AS missing,
       SUM(CASE WHEN v.health_status = 'Deceased' THEN 1 ELSE 0 END) AS deceased
  FROM disasters d
  LEFT JOIN victims v ON v.disaster_id = d.disaster_id
 GROUP BY d.disaster_id, d.title
 ORDER BY total_victims DESC;

-- ---------------------------------------------------------------------
-- Q2. Shelters that are almost full (85% or more), with their province
--     Techniques: JOIN, calculated column, WHERE, ORDER BY
--     Use: tells coordinators where new capacity is needed urgently
-- ---------------------------------------------------------------------
SELECT '=== Q2: Shelters at 85% capacity or more ===' AS query;
SELECT s.name                                               AS shelter,
       CONCAT(l.province, IFNULL(CONCAT(' / ', l.district), '')) AS location,
       s.capacity,
       s.current_occupancy,
       s.capacity - s.current_occupancy                     AS free_places,
       ROUND(s.current_occupancy * 100 / s.capacity, 1)     AS occupancy_pct,
       s.status
  FROM shelters s
  JOIN locations l ON l.location_id = s.location_id
 WHERE s.current_occupancy * 100 / s.capacity >= 85
 ORDER BY occupancy_pct DESC;

-- ---------------------------------------------------------------------
-- Q3. Shelter capacity per province
--     Techniques: LEFT JOIN, GROUP BY, COUNT, SUM, AVG, ORDER BY
--     Use: compares how much shelter capacity each province has
-- ---------------------------------------------------------------------
SELECT '=== Q3: Shelter capacity per province ===' AS query;
SELECT l.province,
       COUNT(s.shelter_id)                                   AS shelters,
       IFNULL(SUM(s.capacity), 0)                            AS total_capacity,
       IFNULL(SUM(s.current_occupancy), 0)                   AS people_sheltered,
       ROUND(AVG(s.current_occupancy * 100 / s.capacity), 1) AS avg_occupancy_pct
  FROM locations l
  LEFT JOIN shelters s ON s.location_id = l.location_id
 GROUP BY l.province
 ORDER BY people_sheltered DESC;

-- ---------------------------------------------------------------------
-- Q4. Cost of aid per disaster and resource category
--     Techniques: 3-table JOIN, GROUP BY on 2 columns, SUM, ORDER BY
--     Use: budget report - where the money went
-- ---------------------------------------------------------------------
SELECT '=== Q4: Aid cost per disaster and category (USD) ===' AS query;
SELECT d.title                         AS disaster,
       r.category,
       SUM(a.quantity)                 AS items_sent,
       SUM(a.quantity * r.unit_cost)   AS total_cost_usd
  FROM resource_allocations a
  JOIN resources r ON r.resource_id = a.resource_id
  JOIN disasters d ON d.disaster_id = a.disaster_id
 GROUP BY d.disaster_id, d.title, r.category
 ORDER BY d.disaster_id, total_cost_usd DESC;

-- ---------------------------------------------------------------------
-- Q5. Each resource's share of everything sent
--     Techniques: JOIN, GROUP BY, SUM, subquery in SELECT, ORDER BY, LIMIT
--     Use: shows which items are in highest demand (top 5)
-- ---------------------------------------------------------------------
SELECT '=== Q5: Top 5 resources by quantity sent ===' AS query;
SELECT r.name                                      AS resource,
       r.unit,
       SUM(a.quantity)                             AS quantity_sent,
       ROUND(SUM(a.quantity) * 100 /
             (SELECT SUM(quantity) FROM resource_allocations), 1) AS pct_of_all_items,
       r.quantity_available                        AS stock_left
  FROM resources r
  JOIN resource_allocations a ON a.resource_id = r.resource_id
 GROUP BY r.resource_id, r.name, r.unit, r.quantity_available
 ORDER BY quantity_sent DESC
 LIMIT 5;

-- ---------------------------------------------------------------------
-- Q6. Shelters that received MORE aid value than the average shelter
--     Techniques: JOIN, GROUP BY, HAVING with a nested subquery, AVG
--     Use: checks whether aid is distributed fairly between shelters
-- ---------------------------------------------------------------------
SELECT '=== Q6: Shelters that received above-average aid value ===' AS query;
SELECT s.name                               AS shelter,
       COUNT(a.allocation_id)               AS deliveries,
       SUM(a.quantity * r.unit_cost)        AS aid_value_usd
  FROM shelters s
  JOIN resource_allocations a ON a.shelter_id  = s.shelter_id
  JOIN resources r            ON r.resource_id = a.resource_id
 GROUP BY s.shelter_id, s.name
HAVING SUM(a.quantity * r.unit_cost) >
       (SELECT AVG(shelter_total)
          FROM (SELECT SUM(a2.quantity * r2.unit_cost) AS shelter_total
                  FROM resource_allocations a2
                  JOIN resources r2 ON r2.resource_id = a2.resource_id
                 WHERE a2.shelter_id IS NOT NULL
                 GROUP BY a2.shelter_id) AS per_shelter)
 ORDER BY aid_value_usd DESC;

-- ---------------------------------------------------------------------
-- Q7. Staff activity: allocations made by each user and their role
--     Techniques: 3-table JOIN, GROUP BY, COUNT, SUM, MIN, MAX, ORDER BY
--     Use: shows workload and responsibility of each coordinator
-- ---------------------------------------------------------------------
SELECT '=== Q7: Allocations made by each staff member ===' AS query;
SELECT u.full_name                         AS staff_member,
       ro.role_name                        AS role,
       COUNT(a.allocation_id)              AS allocations,
       SUM(a.quantity * r.unit_cost)       AS value_usd,
       MIN(a.allocated_at)                 AS first_allocation,
       MAX(a.allocated_at)                 AS last_allocation
  FROM users u
  JOIN roles ro                 ON ro.role_id     = u.role_id
  JOIN resource_allocations a   ON a.allocated_by = u.user_id
  JOIN resources r              ON r.resource_id  = a.resource_id
 GROUP BY u.user_id, u.full_name, ro.role_name
 ORDER BY value_usd DESC;

-- ---------------------------------------------------------------------
-- Q8. People NOT in a shelter (in hospital, missing, deceased) for
--     disasters that are still open (not Resolved)
--     Techniques: JOIN, subquery with IN, date function, ORDER BY FIELD
--     Use: follow-up list for hospitals and search-and-rescue teams
-- ---------------------------------------------------------------------
SELECT '=== Q8: People not in any shelter, open disasters (follow-up list) ===' AS query;
SELECT v.victim_id,
       v.full_name,
       v.age,
       v.health_status,
       d.title                                         AS disaster,
       DATEDIFF(v.registered_at, d.started_at)         AS days_after_event
  FROM victims v
  JOIN disasters d ON d.disaster_id = v.disaster_id
 WHERE v.shelter_id IS NULL
   AND v.health_status IN ('Critical', 'Missing', 'Deceased')
   AND v.disaster_id IN (SELECT disaster_id
                           FROM disasters
                          WHERE status <> 'Resolved')
 ORDER BY FIELD(v.health_status, 'Critical', 'Missing', 'Deceased'), v.victim_id;
