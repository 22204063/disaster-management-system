-- =====================================================================
--  DISASTER MANAGEMENT SYSTEM  -  CMPE344 Term Project
--  Case   : 6 February 2023 Kahramanmaraş earthquakes (Türkiye)
--  File   : 02_sample_data.sql   (STEP 2 - DML / SAMPLE DATA)
--  DBMS   : MySQL 8.0+
--  Run AFTER 01_schema.sql. Safe to run again: it empties the tables
--  first and reloads everything.
--
--  DATA SOURCES
--   * Earthquakes : USGS Earthquake Catalog (event IDs in source_ref)
--                   us6000jllz, us6000jlm1, us6000jlqa, us6000jqcn
--                   Times are UTC, exactly as published by USGS.
--   * Flood       : ReliefWeb FL-2023-000040-TUR (Şanlıurfa / Adıyaman)
--   * Provinces   : the 11 provinces officially declared affected
--   * Coordinates : epicentres from USGS; province centres approximate
--
--  FICTIONAL DATA (to protect personal privacy)
--   * All victims, users and shelter names are fictional / simulated.
--   * Shelter occupancy figures and stock levels are simulated.
--
--  DEMO LOGIN ACCOUNTS (passwords are stored as secure scrypt hashes)
--   username     password      role
--   admin        Admin@2026    Admin
--   coord.ayse   Coord@2026    Coordinator
--   coord.mehmet Coord@2026    Coordinator
--   field.ali    Field@2026    Field Staff
--   field.zeynep Field@2026    Field Staff
--   field.emre   Field@2026    Field Staff
--   viewer.ngo   Viewer@2026   Viewer
-- =====================================================================

SET NAMES utf8mb4;
USE disaster_management;

-- Tell the Step 3 triggers that sample data is loading, so they do not
-- change stock levels or shelter occupancy (switched off again at the end)
SET @dms_seeding = 1;

-- Empty all tables (children first) and reset AUTO_INCREMENT counters
SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE audit_log;
TRUNCATE TABLE resource_allocations;
TRUNCATE TABLE victims;
TRUNCATE TABLE resources;
TRUNCATE TABLE shelters;
TRUNCATE TABLE disasters;
TRUNCATE TABLE locations;
TRUNCATE TABLE users;
TRUNCATE TABLE roles;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- 1. ROLES
-- ---------------------------------------------------------------------
INSERT INTO roles (role_id, role_name, description) VALUES
(1, 'Admin',       'Manages user accounts, roles and the whole system'),
(2, 'Coordinator', 'Full access to disaster data: disasters, shelters, resources and allocations'),
(3, 'Field Staff', 'Registers victims and updates shelter information in the field'),
(4, 'Viewer',      'Read-only access to reports and statistics (e.g. NGOs, press)');

-- ---------------------------------------------------------------------
-- 2. USERS  (fictional staff)
-- ---------------------------------------------------------------------
INSERT INTO users (user_id, username, password_hash, full_name, email, phone, role_id, is_active) VALUES
(1, 'admin',        'scrypt:32768:8:1$u85lZ50e8w0r7aBC$c7d32e439666a5a3211f776bc14b2781809fc227f1319473dd32dac741e4d44156ac8099f73a4767e14a256aca112d066413164a2acd41ff66a2f0034040f2e6', 'System Administrator', 'admin@dms-project.org',        '+90 312 000 0001', 1, 1),
(2, 'coord.ayse',   'scrypt:32768:8:1$6Ow1ywnqwA0FTxFN$15c4b1203d875dd1000344e2a2c242786b90792d96b734cf642575359858f1ada82f13d1208dbecc5a0a7d7f3e1482b7e7d439b7b1c0cbaf6c28342357f63868', 'Ayşe Kaya',            'ayse.kaya@dms-project.org',    '+90 344 000 0002', 2, 1),
(3, 'coord.mehmet', 'scrypt:32768:8:1$6Ow1ywnqwA0FTxFN$15c4b1203d875dd1000344e2a2c242786b90792d96b734cf642575359858f1ada82f13d1208dbecc5a0a7d7f3e1482b7e7d439b7b1c0cbaf6c28342357f63868', 'Mehmet Demir',         'mehmet.demir@dms-project.org', '+90 326 000 0003', 2, 1),
(4, 'field.ali',    'scrypt:32768:8:1$qAShCQG1GZULppAP$68c52cd091ce67543b4ca02e6b54222737599a6b4dd2dddcf80fb79cb7bb1c10b8de9310610c9202ca9812b5c66e52455a665e88bf49ee11aacc8f97ac072ddf', 'Ali Yılmaz',           'ali.yilmaz@dms-project.org',   '+90 342 000 0004', 3, 1),
(5, 'field.zeynep', 'scrypt:32768:8:1$qAShCQG1GZULppAP$68c52cd091ce67543b4ca02e6b54222737599a6b4dd2dddcf80fb79cb7bb1c10b8de9310610c9202ca9812b5c66e52455a665e88bf49ee11aacc8f97ac072ddf', 'Zeynep Şahin',         'zeynep.sahin@dms-project.org', '+90 416 000 0005', 3, 1),
(6, 'field.emre',   'scrypt:32768:8:1$qAShCQG1GZULppAP$68c52cd091ce67543b4ca02e6b54222737599a6b4dd2dddcf80fb79cb7bb1c10b8de9310610c9202ca9812b5c66e52455a665e88bf49ee11aacc8f97ac072ddf', 'Emre Çelik',           'emre.celik@dms-project.org',   '+90 422 000 0006', 3, 1),
(7, 'viewer.ngo',   'scrypt:32768:8:1$eQx2oRoZq5Rv3IuD$31b036a85a60487eba8027937336f56fefa4d54fd567bbf45ee37684258453d38766f8b8cc3796c157bb2ebb8f00f2fb8fddc55168b4ddd9a7d1e70a4ffc8b29', 'NGO Observer',         'observer@ngo-example.org',     NULL,               4, 1);

-- ---------------------------------------------------------------------
-- 3. LOCATIONS
--    1-11 : the 11 affected provinces (province centre, approx. coords)
--    12-15: epicentre districts (exact USGS epicentre coordinates)
-- ---------------------------------------------------------------------
INSERT INTO locations (location_id, country, province, district, address, latitude, longitude) VALUES
( 1, 'Türkiye', 'Kahramanmaraş', NULL,      'Province centre', 37.575300, 36.922800),
( 2, 'Türkiye', 'Hatay',         'Antakya', 'Province centre', 36.202500, 36.160600),
( 3, 'Türkiye', 'Gaziantep',     NULL,      'Province centre', 37.066200, 37.383300),
( 4, 'Türkiye', 'Malatya',       NULL,      'Province centre', 38.355400, 38.333500),
( 5, 'Türkiye', 'Adıyaman',      NULL,      'Province centre', 37.763600, 38.277300),
( 6, 'Türkiye', 'Osmaniye',      NULL,      'Province centre', 37.074600, 36.246400),
( 7, 'Türkiye', 'Diyarbakır',    NULL,      'Province centre', 37.914400, 40.230600),
( 8, 'Türkiye', 'Şanlıurfa',     NULL,      'Province centre', 37.167400, 38.795500),
( 9, 'Türkiye', 'Kilis',         NULL,      'Province centre', 36.718400, 37.121200),
(10, 'Türkiye', 'Adana',         NULL,      'Province centre', 37.000000, 35.321300),
(11, 'Türkiye', 'Elazığ',        NULL,      'Province centre', 38.674800, 39.222500),
(12, 'Türkiye', 'Kahramanmaraş', 'Pazarcık','M7.8 epicentre (USGS)', 37.226000, 37.014000),
(13, 'Türkiye', 'Kahramanmaraş', 'Elbistan','M7.5 epicentre (USGS)', 38.011000, 37.196000),
(14, 'Türkiye', 'Gaziantep',     'Nurdağı', 'M6.7 epicentre (USGS)', 37.189000, 36.893000),
(15, 'Türkiye', 'Hatay',         'Defne',   'M6.3 epicentre (USGS)', 36.162000, 36.025000);

-- ---------------------------------------------------------------------
-- 4. DISASTERS  (real events; times in UTC)
-- ---------------------------------------------------------------------
INSERT INTO disasters (disaster_id, title, disaster_type, severity, status, magnitude, depth_km,
                       location_id, started_at, ended_at, description, source_ref, reported_by) VALUES
(1, 'Pazarcık Earthquake (Mw 7.8)', 'Earthquake', 'Critical', 'Active', 7.8, 10.0,
    12, '2023-02-06 01:17:34', NULL,
    'Main shock of the Kahramanmaraş sequence on the East Anatolian Fault. Strong shaking across 11 provinces of south-central Türkiye and northwest Syria.',
    'USGS us6000jllz', 2),
(2, 'Nurdağı Aftershock (Mw 6.7)', 'Aftershock', 'High', 'Contained', 6.7, 9.8,
    14, '2023-02-06 01:28:15', '2023-02-06 23:59:59',
    'Largest early aftershock, about 11 minutes after the main shock.',
    'USGS us6000jlm1', 2),
(3, 'Elbistan Earthquake (Mw 7.5)', 'Earthquake', 'Critical', 'Active', 7.5, 7.4,
    13, '2023-02-06 10:24:48', NULL,
    'Second major earthquake, about 9 hours after the main shock and roughly 95 km to the north-east.',
    'USGS us6000jlqa', 3),
(4, 'Hatay Earthquake (Mw 6.3)', 'Aftershock', 'High', 'Contained', 6.3, 16.0,
    15, '2023-02-20 17:04:29', '2023-02-27 18:00:00',
    'Strong aftershock near Uzunbağ, Defne district, south-west of Antakya, two weeks after the main shock.',
    'USGS us6000jqcn', 3),
(5, 'Şanlıurfa and Adıyaman Floods', 'Flood', 'High', 'Resolved', NULL, NULL,
    8, '2023-03-15 00:00:00', '2023-03-20 18:00:00',
    'Flash floods after torrential rain in two earthquake-affected provinces; tent and container camps of earthquake survivors were flooded.',
    'ReliefWeb FL-2023-000040-TUR', 2);

-- ---------------------------------------------------------------------
-- 5. SHELTERS  (fictional names in real cities; simulated figures)
--    current_occupancy also counts people not individually registered
-- ---------------------------------------------------------------------
INSERT INTO shelters (shelter_id, name, location_id, capacity, current_occupancy, contact_phone, status) VALUES
( 1, 'Kahramanmaraş Stadium Tent City',  1, 5000, 4200, '+90 344 100 0001', 'Open'),
( 2, 'Antakya Container City',           2, 3000, 3000, '+90 326 100 0002', 'Full'),
( 3, 'Gaziantep Sports Hall Shelter',    3,  800,  640, '+90 342 100 0003', 'Open'),
( 4, 'Malatya University Dormitories',   4, 1200,  950, '+90 422 100 0004', 'Open'),
( 5, 'Adıyaman Tent City',               5, 2500, 2100, '+90 416 100 0005', 'Open'),
( 6, 'Osmaniye School Shelter',          6,  400,  310, '+90 328 100 0006', 'Open'),
( 7, 'Pazarcık Field Camp',             12, 1500, 1320, '+90 344 100 0007', 'Open'),
( 8, 'Elbistan Container Camp',         13, 1000,  870, '+90 344 100 0008', 'Open'),
( 9, 'Nurdağı Field Camp',              14,  600,  590, '+90 342 100 0009', 'Open'),
(10, 'Şanlıurfa Riverside Tent Camp',    8, 2000,    0, '+90 414 100 0010', 'Closed'),
(11, 'Adana Guesthouse Shelter',        10,  700,  520, '+90 322 100 0011', 'Open'),
(12, 'Diyarbakır Sports Complex Shelter',7,  900,  410, '+90 412 100 0012', 'Open');

-- ---------------------------------------------------------------------
-- 6. VICTIMS  (ALL FICTIONAL - no real persons)
--    shelter_id is NULL for people in hospital, missing or deceased
-- ---------------------------------------------------------------------
INSERT INTO victims (victim_id, full_name, age, gender, health_status, disaster_id, shelter_id, registered_at) VALUES
( 1, 'Fatma Arslan',      42, 'Female', 'Safe',     1,    1, '2023-02-06 09:15:00'),
( 2, 'Hasan Arslan',      45, 'Male',   'Injured',  1,    1, '2023-02-06 09:20:00'),
( 3, 'Elif Arslan',       12, 'Female', 'Safe',     1,    1, '2023-02-06 09:22:00'),
( 4, 'Mustafa Koç',       67, 'Male',   'Critical', 1, NULL, '2023-02-06 11:40:00'),
( 5, 'Hatice Öztürk',     35, 'Female', 'Safe',     1,    7, '2023-02-06 14:05:00'),
( 6, 'Yusuf Öztürk',       8, 'Male',   'Safe',     1,    7, '2023-02-06 14:07:00'),
( 7, 'İbrahim Aydın',     51, 'Male',   'Missing',  1, NULL, '2023-02-07 08:00:00'),
( 8, 'Merve Yıldız',      28, 'Female', 'Injured',  1,    2, '2023-02-07 10:30:00'),
( 9, 'Ahmet Yıldız',      31, 'Male',   'Safe',     1,    2, '2023-02-07 10:32:00'),
(10, 'Emine Polat',       73, 'Female', 'Deceased', 1, NULL, '2023-02-08 16:00:00'),
(11, 'Ömer Kurt',         19, 'Male',   'Safe',     1,    3, '2023-02-07 12:10:00'),
(12, 'Selin Doğan',       24, 'Female', 'Safe',     1,    6, '2023-02-08 09:45:00'),
(13, 'Burak Şimşek',      39, 'Male',   'Injured',  1,   11, '2023-02-09 13:20:00'),
(14, 'Gülsüm Erdoğan',    58, 'Female', 'Safe',     1,   12, '2023-02-10 10:00:00'),
(15, 'Can Aksoy',         16, 'Male',   'Safe',     2,    9, '2023-02-06 15:30:00'),
(16, 'Derya Aksoy',       44, 'Female', 'Injured',  2,    9, '2023-02-06 15:35:00'),
(17, 'Kemal Tekin',       62, 'Male',   'Critical', 2, NULL, '2023-02-06 18:10:00'),
(18, 'Sultan Bulut',      37, 'Female', 'Safe',     3,    8, '2023-02-06 19:00:00'),
(19, 'Murat Bulut',       40, 'Male',   'Injured',  3,    8, '2023-02-06 19:05:00'),
(20, 'Esra Güneş',        22, 'Female', 'Safe',     3,    4, '2023-02-07 11:00:00'),
(21, 'Osman Kılıç',       55, 'Male',   'Missing',  3, NULL, '2023-02-07 15:45:00'),
(22, 'Ayten Çetin',       48, 'Female', 'Safe',     3,    5, '2023-02-08 08:30:00'),
(23, 'Hüseyin Çetin',      5, 'Male',   'Safe',     3,    5, '2023-02-08 08:32:00'),
(24, 'Kübra Yavuz',       29, 'Female', 'Injured',  3,    4, '2023-02-09 17:15:00'),
(25, 'Serkan Özdemir',    33, 'Male',   'Injured',  4,    2, '2023-02-20 21:00:00'),
(26, 'Nur Özdemir',       30, 'Female', 'Safe',     4,    2, '2023-02-20 21:05:00'),
(27, 'Ramazan Acar',      70, 'Male',   'Critical', 4, NULL, '2023-02-20 22:30:00'),
(28, 'Leyla Karaca',      26, 'Female', 'Safe',     5,   12, '2023-03-15 10:00:00'),
(29, 'Yasin Karaca',       3, 'Male',   'Safe',     5,   12, '2023-03-15 10:02:00'),
(30, 'Halil Taş',         46, 'Male',   'Missing',  5, NULL, '2023-03-15 13:40:00');

-- ---------------------------------------------------------------------
-- 7. RESOURCES  (realistic relief items; approximate unit costs in USD)
--    quantity_available = stock remaining in the central warehouse
-- ---------------------------------------------------------------------
INSERT INTO resources (resource_id, name, category, unit, quantity_available, unit_cost) VALUES
( 1, 'Family Tent (5-person)',    'Shelter',   'piece',   1800,  250.00),
( 2, 'Container Home',            'Shelter',   'unit',     120, 6000.00),
( 3, 'Sleeping Bag',              'Shelter',   'piece',   4200,   20.00),
( 4, 'Wool Blanket',              'Clothing',  'piece',   9500,    8.00),
( 5, 'Winter Jacket',             'Clothing',  'piece',   3100,   30.00),
( 6, 'Drinking Water (1.5 L)',    'Water',     'bottle', 60000,    0.40),
( 7, 'Hot Meal Ration',           'Food',      'portion',25000,    3.00),
( 8, 'Baby Formula',              'Food',      'box',     1400,   12.00),
( 9, 'First Aid Kit',             'Medical',   'kit',     2600,   25.00),
(10, 'Hygiene Kit',               'Medical',   'kit',     5200,   15.00),
(11, 'Portable Generator (5 kW)', 'Equipment', 'piece',     60,  900.00),
(12, 'Electric Space Heater',     'Equipment', 'piece',    750,   60.00);

-- ---------------------------------------------------------------------
-- 8. RESOURCE_ALLOCATIONS  (simulated deliveries)
-- ---------------------------------------------------------------------
INSERT INTO resource_allocations (allocation_id, resource_id, disaster_id, shelter_id, quantity, allocated_by, allocated_at, notes) VALUES
( 1,  1, 1,  1,  900, 2, '2023-02-06 18:00:00', 'First tent convoy to the stadium'),
( 2,  4, 1,  1, 4000, 2, '2023-02-06 18:30:00', 'Night temperatures below zero'),
( 3,  6, 1,  1, 15000,2, '2023-02-07 07:00:00', NULL),
( 4,  7, 1,  1, 8000, 2, '2023-02-07 11:00:00', 'Mobile kitchen support'),
( 5,  1, 1,  7,  300, 2, '2023-02-07 09:00:00', NULL),
( 6,  9, 1,  7,  250, 2, '2023-02-07 09:30:00', NULL),
( 7,  2, 1,  2,  150, 3, '2023-02-15 10:00:00', 'Container city phase 1'),
( 8,  6, 1,  2, 12000,3, '2023-02-08 08:00:00', NULL),
( 9, 10, 1,  2, 1500, 3, '2023-02-09 12:00:00', NULL),
(10,  8, 1,  3,  200, 2, '2023-02-08 14:00:00', 'Families with infants'),
(11,  5, 1,  6,  300, 2, '2023-02-09 10:00:00', NULL),
(12,  1, 2,  9,  120, 2, '2023-02-06 20:00:00', NULL),
(13,  9, 2,  9,  150, 2, '2023-02-06 20:15:00', NULL),
(14,  1, 3,  8,  250, 3, '2023-02-07 06:00:00', NULL),
(15, 12, 3,  8,  200, 3, '2023-02-07 16:00:00', 'Heavy snowfall in Elbistan'),
(16, 11, 3,  4,   15, 3, '2023-02-08 10:00:00', 'Backup power for dormitories'),
(17,  3, 3,  5, 1200, 3, '2023-02-08 12:00:00', NULL),
(18,  7, 3,  5, 5000, 3, '2023-02-08 13:00:00', NULL),
(19,  9, 4,  2,  300, 3, '2023-02-20 22:00:00', 'Aftershock casualties'),
(20,  4, 5, 12,  600, 2, '2023-03-15 15:00:00', 'Flood evacuees from Şanlıurfa camp'),
(21,  6, 5, 12, 5000, 2, '2023-03-15 15:30:00', NULL),
(22, 10, 5, NULL, 400,2, '2023-03-16 09:00:00', 'Distributed directly in flooded districts');

-- Loading finished: triggers work normally again
SET @dms_seeding = NULL;

-- ---------------------------------------------------------------------
-- Summary check: number of rows in every table
-- ---------------------------------------------------------------------
SELECT 'roles' AS table_name, COUNT(*) AS row_count FROM roles
UNION ALL SELECT 'users',                COUNT(*) FROM users
UNION ALL SELECT 'locations',            COUNT(*) FROM locations
UNION ALL SELECT 'disasters',            COUNT(*) FROM disasters
UNION ALL SELECT 'shelters',             COUNT(*) FROM shelters
UNION ALL SELECT 'victims',              COUNT(*) FROM victims
UNION ALL SELECT 'resources',            COUNT(*) FROM resources
UNION ALL SELECT 'resource_allocations', COUNT(*) FROM resource_allocations
UNION ALL SELECT 'audit_log',            COUNT(*) FROM audit_log;
