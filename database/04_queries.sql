-- ============================================================
-- DISASTER MANAGEMENT SYSTEM
-- CMPE344 - Database Management Systems and Programming II
-- Member 3: Management Queries
-- DBMS: MySQL 8.0+
-- Run after 01_schema.sql, 02_sample_data.sql and 03_plsql.sql
-- ============================================================

USE disaster_management;

-- ------------------------------------------------------------
-- QUERY 1: Victims of each disaster by health status
-- LEFT JOIN, GROUP BY, COUNT, SUM(CASE)
-- ------------------------------------------------------------
SELECT d.title AS disaster,
       COUNT(v.victim_id) AS total_victims,
       SUM(CASE WHEN v.health_status = 'Safe'     THEN 1 ELSE 0 END) AS safe,
       SUM(CASE WHEN v.health_status = 'Injured'  THEN 1 ELSE 0 END) AS injured,
       SUM(CASE WHEN v.health_status = 'Critical' THEN 1 ELSE 0 END) AS critical,
       SUM(CASE WHEN v.health_status = 'Missing'  THEN 1 ELSE 0 END) AS missing,
       SUM(CASE WHEN v.health_status = 'Deceased' THEN 1 ELSE 0 END) AS deceased
FROM disasters d
LEFT JOIN victims v ON v.disaster_id = d.disaster_id
GROUP BY d.disaster_id, d.title
ORDER BY total_victims DESC;

-- ------------------------------------------------------------
-- QUERY 2: Shelters at 85% capacity or more
-- JOIN, calculated columns, WHERE, ORDER BY
-- ------------------------------------------------------------
SELECT s.name AS shelter,
       CONCAT(l.province, IFNULL(CONCAT(' / ', l.district), '')) AS location,
       s.capacity,
       s.current_occupancy,
       s.capacity - s.current_occupancy AS free_places,
       ROUND(s.current_occupancy * 100 / s.capacity, 1) AS occupancy_pct,
       s.status
FROM shelters s
JOIN locations l ON l.location_id = s.location_id
WHERE s.current_occupancy * 100 / s.capacity >= 85
ORDER BY occupancy_pct DESC;

-- ------------------------------------------------------------
-- QUERY 3: Shelter capacity per province
-- LEFT JOIN, GROUP BY, COUNT, SUM, AVG
-- ------------------------------------------------------------
SELECT l.province,
       COUNT(s.shelter_id) AS shelters,
       IFNULL(SUM(s.capacity), 0) AS total_capacity,
       IFNULL(SUM(s.current_occupancy), 0) AS people_sheltered,
       ROUND(AVG(s.current_occupancy * 100 / s.capacity), 1) AS avg_occupancy_pct
FROM locations l
LEFT JOIN shelters s ON s.location_id = l.location_id
GROUP BY l.province
ORDER BY people_sheltered DESC;

-- ------------------------------------------------------------
-- QUERY 4: Aid cost per disaster and category (USD)
-- 3-table JOIN, GROUP BY two columns, SUM
-- ------------------------------------------------------------
SELECT d.title AS disaster,
       r.category,
       SUM(a.quantity) AS items_sent,
       SUM(a.quantity * r.unit_cost) AS total_cost_usd
FROM resource_allocations a
JOIN resources r ON r.resource_id = a.resource_id
JOIN disasters d ON d.disaster_id = a.disaster_id
GROUP BY d.disaster_id, d.title, r.category
ORDER BY d.disaster_id, total_cost_usd DESC;

-- ------------------------------------------------------------
-- QUERY 5: Top 5 resources by quantity sent
-- JOIN, GROUP BY, subquery in SELECT, LIMIT
-- ------------------------------------------------------------
SELECT r.name AS resource,
       r.unit,
       SUM(a.quantity) AS quantity_sent,
       ROUND(SUM(a.quantity) * 100 /
             (SELECT SUM(quantity) FROM resource_allocations), 1) AS pct_of_all_items,
       r.quantity_available AS stock_left
FROM resources r
JOIN resource_allocations a ON a.resource_id = r.resource_id
GROUP BY r.resource_id, r.name, r.unit, r.quantity_available
ORDER BY quantity_sent DESC
LIMIT 5;

-- ------------------------------------------------------------
-- QUERY 6: Shelters that received above-average aid value
-- JOIN, GROUP BY, HAVING with nested subquery, AVG
-- ------------------------------------------------------------
SELECT s.name AS shelter,
       COUNT(a.allocation_id) AS deliveries,
       SUM(a.quantity * r.unit_cost) AS aid_value_usd
FROM shelters s
JOIN resource_allocations a ON a.shelter_id = s.shelter_id
JOIN resources r ON r.resource_id = a.resource_id
GROUP BY s.shelter_id, s.name
HAVING SUM(a.quantity * r.unit_cost) > (
    SELECT AVG(shelter_total)
    FROM (
        SELECT SUM(a2.quantity * r2.unit_cost) AS shelter_total
        FROM resource_allocations a2
        JOIN resources r2 ON r2.resource_id = a2.resource_id
        WHERE a2.shelter_id IS NOT NULL
        GROUP BY a2.shelter_id
    ) AS per_shelter
)
ORDER BY aid_value_usd DESC;

-- ------------------------------------------------------------
-- QUERY 7: Allocations made by each staff member
-- 4-table JOIN, GROUP BY, COUNT, SUM, MIN, MAX
-- ------------------------------------------------------------
SELECT u.full_name AS staff_member,
       ro.role_name AS role,
       COUNT(a.allocation_id) AS allocations,
       SUM(a.quantity * r.unit_cost) AS value_usd,
       MIN(a.allocated_at) AS first_allocation,
       MAX(a.allocated_at) AS last_allocation
FROM users u
JOIN roles ro ON ro.role_id = u.role_id
JOIN resource_allocations a ON a.allocated_by = u.user_id
JOIN resources r ON r.resource_id = a.resource_id
GROUP BY u.user_id, u.full_name, ro.role_name
ORDER BY value_usd DESC;

-- ------------------------------------------------------------
-- QUERY 8: Critical, missing or deceased people without a shelter
--          in disasters that are still open
-- JOIN, subquery with IN, DATEDIFF
-- ------------------------------------------------------------
SELECT v.victim_id,
       v.full_name,
       v.age,
       v.health_status,
       d.title AS disaster,
       DATEDIFF(v.registered_at, d.started_at) AS days_after_event
FROM victims v
JOIN disasters d ON d.disaster_id = v.disaster_id
WHERE v.shelter_id IS NULL
  AND v.health_status IN ('Critical', 'Missing', 'Deceased')
  AND v.disaster_id IN (
      SELECT disaster_id FROM disasters WHERE status <> 'Resolved'
  )
ORDER BY FIELD(v.health_status, 'Critical', 'Missing', 'Deceased'), v.victim_id;

-- View: active_disasters
-- Displays disasters that are not resolved yet (status Active or
-- Contained), ordered from most recently created to oldest.
CREATE OR REPLACE VIEW active_disasters AS
SELECT
    disaster_id,
    title,
    disaster_type,
    severity,
    location_id ,
    created_at
FROM disasters
WHERE status IN ('Active', 'Contained')
ORDER BY created_at DESC;

-- View: disaster_summary_by_location
-- Summarizes total disasters, active disasters, and total recorded victims per location_id,
-- using a LEFT JOIN so locations with zero victims still appear.
CREATE OR REPLACE VIEW disaster_summary_by_location AS
SELECT
    d.location_id,
    COUNT(DISTINCT d.disaster_id) AS total_disasters,
    COUNT(DISTINCT CASE WHEN d.status = 'Active' THEN d.disaster_id END) AS active_disasters,
    COUNT(v.victim_id) AS total_victims
FROM disasters d
LEFT JOIN victims v
    ON d.disaster_id = v.disaster_id
GROUP BY d.location_id;

-- Query: Retrieves locations that currently have active disasters,
-- ordered from highest to lowest total victim count.
SELECT
    location_id,
    total_disasters,
    active_disasters,
    total_victims
FROM disaster_summary_by_location
WHERE active_disasters > 0
ORDER BY total_victims DESC;

-- Query: Retrieves all locations from the summary view (including those
-- without active disasters), ordered from highest to lowest total victim count.
SELECT *
FROM disaster_summary_by_location
ORDER BY total_victims DESC;


-- Retrieve all in-stock Medical resources, including the total value
-- (quantity_available * unit_cost) for each item, ordered alphabetically by name.
SELECT
    resource_id,
    name,
    unit,
    quantity_available,
    unit_cost,
    (quantity_available * unit_cost) AS line_total_value
FROM resources
WHERE category = 'Medical'
  AND quantity_available > 0
ORDER BY name ASC;

-- List the top 10 most expensive resources based on unit_cost
-- along with their category, unit, and available stock.

SELECT
    resource_id,
    name,
    category,
    unit,
    unit_cost,
    quantity_available
FROM resources
ORDER BY unit_cost DESC
LIMIT 10;

-- Search for resources whose name contains the keyword 'blanket'
-- to check stock levels, unit details, and cost.

SELECT
    resource_id,
    name,
    category,
    unit,
    quantity_available,
    unit_cost
FROM resources
WHERE name LIKE '%blanket%';

-- Query: Use the active_disasters view
SELECT * FROM active_disasters;


-- ============================================================
-- ADVANCED QUERIES (MySQL 8: CTE, window functions,
-- correlated subqueries, EXISTS / NOT EXISTS)
-- ============================================================

-- ------------------------------------------------------------
-- QUERY 9: Ranking of shelters inside each province
-- CTE (WITH), window function RANK() OVER (PARTITION BY ...)
-- Management question: which shelter is under the most pressure
-- in every province?
-- ------------------------------------------------------------
WITH shelter_load AS (
    SELECT l.province,
           s.name AS shelter,
           s.capacity,
           s.current_occupancy,
           ROUND(s.current_occupancy * 100 / s.capacity, 1) AS occupancy_pct
    FROM shelters s
    JOIN locations l ON l.location_id = s.location_id
    WHERE s.status <> 'Closed'
)
SELECT province,
       shelter,
       occupancy_pct,
       RANK() OVER (PARTITION BY province ORDER BY occupancy_pct DESC) AS rank_in_province,
       ROUND(AVG(occupancy_pct) OVER (PARTITION BY province), 1)       AS province_avg_pct
FROM shelter_load
ORDER BY province, rank_in_province;

-- ------------------------------------------------------------
-- QUERY 10: Running total of aid sent for the main earthquake
-- Window function SUM() OVER (ORDER BY ...) = cumulative total
-- Management question: how fast did the aid value grow day by day?
-- ------------------------------------------------------------
SELECT DATE(a.allocated_at)                         AS day,
       COUNT(*)                                     AS deliveries,
       SUM(a.quantity * r.unit_cost)                AS value_that_day_usd,
       SUM(SUM(a.quantity * r.unit_cost))
           OVER (ORDER BY DATE(a.allocated_at))     AS running_total_usd
FROM resource_allocations a
JOIN resources r ON r.resource_id = a.resource_id
WHERE a.disaster_id = 1
GROUP BY DATE(a.allocated_at)
ORDER BY day;

-- ------------------------------------------------------------
-- QUERY 11: For every disaster, the shelter that received the
-- most aid value
-- Derived table + correlated subquery with MAX
-- ------------------------------------------------------------
SELECT t.disaster,
       t.shelter,
       t.aid_value_usd
FROM (
    SELECT d.disaster_id,
           d.title AS disaster,
           s.name  AS shelter,
           SUM(a.quantity * r.unit_cost) AS aid_value_usd
    FROM resource_allocations a
    JOIN disasters d ON d.disaster_id = a.disaster_id
    JOIN shelters  s ON s.shelter_id  = a.shelter_id
    JOIN resources r ON r.resource_id = a.resource_id
    GROUP BY d.disaster_id, d.title, s.shelter_id, s.name
) AS t
WHERE t.aid_value_usd = (
    SELECT MAX(x.total)
    FROM (
        SELECT a2.disaster_id, SUM(a2.quantity * r2.unit_cost) AS total
        FROM resource_allocations a2
        JOIN resources r2 ON r2.resource_id = a2.resource_id
        WHERE a2.shelter_id IS NOT NULL
        GROUP BY a2.disaster_id, a2.shelter_id
    ) AS x
    WHERE x.disaster_id = t.disaster_id
)
ORDER BY t.aid_value_usd DESC;

-- ------------------------------------------------------------
-- QUERY 12: Open shelters that have people but have NOT received
-- any medical supplies yet
-- Correlated subquery with NOT EXISTS + EXISTS
-- ------------------------------------------------------------
SELECT s.shelter_id,
       s.name AS shelter,
       l.province,
       s.current_occupancy AS people
FROM shelters s
JOIN locations l ON l.location_id = s.location_id
WHERE s.status <> 'Closed'
  AND EXISTS (SELECT 1 FROM victims v WHERE v.shelter_id = s.shelter_id)
  AND NOT EXISTS (
        SELECT 1
        FROM resource_allocations a
        JOIN resources r ON r.resource_id = a.resource_id
        WHERE a.shelter_id = s.shelter_id
          AND r.category = 'Medical'
  )
ORDER BY people DESC;


-- ------------------------------------------------------------
-- QUERY 13 (Alexandra Mwemena): Disasters with more recorded victims
-- than the average disaster
-- 2 LEFT JOINs, GROUP BY, HAVING with a nested subquery, AVG
-- ------------------------------------------------------------
SELECT
    d.disaster_id,
    d.title,
    l.district,                    -- Name from locations table instead of ID
    d.severity,
    d.status,
    COUNT(v.victim_id) AS recorded_victims
FROM disasters d
LEFT JOIN locations l ON d.location_id = l.location_id   -- Bring in the location name
LEFT JOIN victims v   ON d.disaster_id = v.disaster_id   -- Count victims per disaster
GROUP BY
    d.disaster_id,
    d.title,
    l.district,                    -- Must match non-aggregated SELECT columns
    d.severity,
    d.status
HAVING COUNT(v.victim_id) > (
    -- Average victim count across all disasters
    SELECT AVG(victim_total)
    FROM (
        SELECT COUNT(victim_id) AS victim_total
        FROM disasters d2
        LEFT JOIN victims v2 ON d2.disaster_id = v2.disaster_id
        GROUP BY d2.disaster_id
    ) AS per_disaster_counts
)
ORDER BY recorded_victims DESC;

-- ------------------------------------------------------------
-- QUERY 14 (Alexandra Mwemena): Month-over-month change in victim
-- registrations. CTE + window function LAG(); COALESCE gives the
-- first month a baseline of 0. Useful for spotting surges in intake.
-- ------------------------------------------------------------
WITH monthly_intake AS (
    SELECT
        DATE_FORMAT(registered_at, '%Y-%m') AS intake_month,       -- Bucket records by year-month
        COUNT(*) AS victims_registered
    FROM victims
    GROUP BY DATE_FORMAT(registered_at, '%Y-%m')
)
SELECT
    intake_month,
    victims_registered,
    LAG(victims_registered) OVER (ORDER BY intake_month) AS prev_month_victims,
    -- COALESCE treats the first month's prior baseline as 0 for a clean delta column
    victims_registered - COALESCE(LAG(victims_registered) OVER (ORDER BY intake_month), 0) AS mom_change
FROM monthly_intake
ORDER BY intake_month;
