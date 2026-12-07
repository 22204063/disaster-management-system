-- =====================================================================
--  DISASTER MANAGEMENT SYSTEM  -  CMPE344 Term Project
--  File   : 03_test_plsql.sql   (STEP 3 - TESTS / OUTPUTS FOR REPORT)
--  Runs every function, procedure and trigger once, including the
--  error cases. Take screenshots of the results for the report.
--  Changes data. To reset afterwards, run 02_sample_data.sql again.
-- =====================================================================

SET NAMES utf8mb4;
USE disaster_management;

-- ---------------------------------------------------------------------
-- TEST 1  FUNCTIONS  F1, F2, F3
-- ---------------------------------------------------------------------
SELECT '=== TEST 1: fn_shelter_occupancy_pct ===' AS test;
SELECT shelter_id, name, capacity, current_occupancy,
       fn_shelter_occupancy_pct(shelter_id) AS occupancy_pct
  FROM shelters
 ORDER BY occupancy_pct DESC;

SELECT '=== TEST 1b: fn_disaster_total_cost + fn_victim_count ===' AS test;
SELECT disaster_id, title,
       fn_victim_count(disaster_id, NULL)      AS all_victims,
       fn_victim_count(disaster_id, 'Injured') AS injured,
       fn_disaster_total_cost(disaster_id)     AS aid_cost_usd
  FROM disasters;

-- ---------------------------------------------------------------------
-- TEST 2  P1 sp_register_victim + triggers T1, T2
-- ---------------------------------------------------------------------
SELECT '=== TEST 2a: register victim in Gaziantep shelter (OK) ===' AS test;
SELECT shelter_id, current_occupancy AS occupancy_before FROM shelters WHERE shelter_id = 3;
CALL sp_register_victim('Deniz Koçak', 34, 'Female', 'Safe', 1, 3, @vid, @msg);
SELECT @vid AS new_victim_id, @msg AS message;
SELECT shelter_id, current_occupancy AS occupancy_after FROM shelters WHERE shelter_id = 3;

SELECT '=== TEST 2b: register victim in a FULL shelter (blocked) ===' AS test;
CALL sp_register_victim('Tarık Uysal', 41, 'Male', 'Safe', 1, 2, @vid, @msg);
SELECT @vid AS new_victim_id, @msg AS message;

SELECT '=== TEST 2c: register victim in a CLOSED shelter (blocked) ===' AS test;
CALL sp_register_victim('Sevgi Uysal', 39, 'Female', 'Safe', 5, 10, @vid, @msg);
SELECT @vid AS new_victim_id, @msg AS message;

-- ---------------------------------------------------------------------
-- TEST 3  P2 sp_transfer_victim + triggers T3, T4
-- ---------------------------------------------------------------------
SELECT '=== TEST 3: move victim 11 from shelter 3 to shelter 4 ===' AS test;
SELECT shelter_id, current_occupancy AS before_move FROM shelters WHERE shelter_id IN (3, 4);
CALL sp_transfer_victim(11, 4, @msg);
SELECT @msg AS message;
SELECT shelter_id, current_occupancy AS after_move FROM shelters WHERE shelter_id IN (3, 4);

SELECT '=== TEST 3b: victim becomes Deceased -> removed from shelter ===' AS test;
UPDATE victims SET health_status = 'Deceased' WHERE victim_id = 2;
SELECT victim_id, full_name, health_status, shelter_id FROM victims WHERE victim_id = 2;

-- ---------------------------------------------------------------------
-- TEST 4  P3 sp_allocate_resource + triggers T6, T7
-- ---------------------------------------------------------------------
SELECT '=== TEST 4a: allocate 100 first aid kits (OK) ===' AS test;
SELECT resource_id, name, quantity_available AS stock_before FROM resources WHERE resource_id = 9;
CALL sp_allocate_resource(9, 3, 8, 100, 3, 'Test allocation', @aid, @msg);
SELECT @aid AS new_allocation_id, @msg AS message;
SELECT resource_id, name, quantity_available AS stock_after FROM resources WHERE resource_id = 9;

SELECT '=== TEST 4b: allocate more generators than in stock (blocked) ===' AS test;
CALL sp_allocate_resource(11, 1, 1, 500, 2, 'Too many', @aid, @msg);
SELECT @aid AS new_allocation_id, @msg AS message;

-- ---------------------------------------------------------------------
-- TEST 5  triggers T8, T9, T10 (change and cancel an allocation)
-- ---------------------------------------------------------------------
SELECT '=== TEST 5: change the test allocation to 150, then cancel it ===' AS test;
SET @last_alloc = (SELECT MAX(allocation_id) FROM resource_allocations);
UPDATE resource_allocations SET quantity = 150 WHERE allocation_id = @last_alloc;
SELECT quantity_available AS stock_after_change FROM resources WHERE resource_id = 9;
DELETE FROM resource_allocations WHERE allocation_id = @last_alloc;
SELECT quantity_available AS stock_after_cancel FROM resources WHERE resource_id = 9;

-- ---------------------------------------------------------------------
-- TEST 6  P4 sp_disaster_summary
-- ---------------------------------------------------------------------
SELECT '=== TEST 6: summary of the Pazarcık earthquake ===' AS test;
CALL sp_disaster_summary(1);

-- ---------------------------------------------------------------------
-- TEST 7  P5 sp_close_disaster + trigger T11
-- ---------------------------------------------------------------------
SELECT '=== TEST 7: close the Nurdağı aftershock, then try again ===' AS test;
CALL sp_close_disaster(2, @msg);
SELECT @msg AS message;
CALL sp_close_disaster(2, @msg);
SELECT @msg AS message;

-- ---------------------------------------------------------------------
-- TEST 8  AUDIT LOG written by all the triggers above
-- ---------------------------------------------------------------------
SELECT '=== TEST 8: audit log ===' AS test;
SELECT log_id, table_name, action, record_id, details FROM audit_log ORDER BY log_id;
