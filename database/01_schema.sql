-- =====================================================================
--  DISASTER MANAGEMENT SYSTEM  -  CMPE344 Term Project
--  File   : 01_schema.sql   (STEP 1 - DESIGN / DDL)
--  DBMS   : MySQL 8.0+
--  Purpose: Creates the database and all 9 tables with primary keys,
--           foreign keys, constraints and default values.
--  Safe to run again: it drops the old tables first.
-- =====================================================================

CREATE DATABASE IF NOT EXISTS disaster_management
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE disaster_management;

-- Drop in reverse dependency order so the script can be re-run
SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS audit_log;
DROP TABLE IF EXISTS resource_allocations;
DROP TABLE IF EXISTS victims;
DROP TABLE IF EXISTS resources;
DROP TABLE IF EXISTS shelters;
DROP TABLE IF EXISTS disasters;
DROP TABLE IF EXISTS locations;
DROP TABLE IF EXISTS users;
DROP TABLE IF EXISTS roles;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- 1. ROLES  - user groups (Admin, Coordinator, Field Staff, Viewer)
-- ---------------------------------------------------------------------
CREATE TABLE roles (
    role_id      INT          NOT NULL AUTO_INCREMENT,
    role_name    VARCHAR(30)  NOT NULL,
    description  VARCHAR(255) NULL,
    CONSTRAINT pk_roles      PRIMARY KEY (role_id),
    CONSTRAINT uq_roles_name UNIQUE (role_name)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 2. USERS  - login / authentication table
-- ---------------------------------------------------------------------
CREATE TABLE users (
    user_id        INT          NOT NULL AUTO_INCREMENT,
    username       VARCHAR(50)  NOT NULL,
    password_hash  VARCHAR(255) NOT NULL,
    full_name      VARCHAR(100) NOT NULL,
    email          VARCHAR(100) NOT NULL,
    phone          VARCHAR(20)  NULL,
    role_id        INT          NOT NULL,
    is_active      TINYINT(1)   NOT NULL DEFAULT 1,
    created_at     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_users          PRIMARY KEY (user_id),
    CONSTRAINT uq_users_username UNIQUE (username),
    CONSTRAINT uq_users_email    UNIQUE (email),
    CONSTRAINT fk_users_role     FOREIGN KEY (role_id)
        REFERENCES roles (role_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_users_active  CHECK (is_active IN (0, 1))
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 3. LOCATIONS  - country / province / district (real coordinates)
-- ---------------------------------------------------------------------
CREATE TABLE locations (
    location_id  INT           NOT NULL AUTO_INCREMENT,
    country      VARCHAR(60)   NOT NULL DEFAULT 'Türkiye',
    province     VARCHAR(60)   NOT NULL,
    district     VARCHAR(60)   NULL,
    address      VARCHAR(150)  NULL,
    latitude     DECIMAL(9,6)  NULL,
    longitude    DECIMAL(9,6)  NULL,
    CONSTRAINT pk_locations      PRIMARY KEY (location_id),
    CONSTRAINT uq_locations      UNIQUE (country, province, district),
    CONSTRAINT chk_loc_latitude  CHECK (latitude  IS NULL OR latitude  BETWEEN -90  AND 90),
    CONSTRAINT chk_loc_longitude CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 4. DISASTERS  - each disaster event (main shocks, aftershocks, ...)
--    started_at is stored in UTC, as published by USGS
--    source_ref = official event ID (e.g. USGS us6000jllz)
-- ---------------------------------------------------------------------
CREATE TABLE disasters (
    disaster_id    INT          NOT NULL AUTO_INCREMENT,
    title          VARCHAR(100) NOT NULL,
    disaster_type  ENUM('Earthquake','Aftershock','Flood','Wildfire','Storm','Landslide','Other')
                                NOT NULL,
    severity       ENUM('Low','Medium','High','Critical')
                                NOT NULL DEFAULT 'Medium',
    status         ENUM('Active','Contained','Resolved')
                                NOT NULL DEFAULT 'Active',
    magnitude      DECIMAL(3,1) NULL,
    depth_km       DECIMAL(5,1) NULL,
    location_id    INT          NOT NULL,
    started_at     DATETIME     NOT NULL,
    ended_at       DATETIME     NULL,
    description    TEXT         NULL,
    source_ref     VARCHAR(100) NULL,
    reported_by    INT          NULL,
    created_at     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_disasters          PRIMARY KEY (disaster_id),
    CONSTRAINT fk_disasters_location FOREIGN KEY (location_id)
        REFERENCES locations (location_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_disasters_reporter FOREIGN KEY (reported_by)
        REFERENCES users (user_id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT uq_disasters_source  UNIQUE (source_ref),
    CONSTRAINT chk_disasters_dates   CHECK (ended_at IS NULL OR ended_at >= started_at),
    CONSTRAINT chk_disasters_mag     CHECK (magnitude IS NULL OR magnitude BETWEEN 0 AND 10),
    CONSTRAINT chk_disasters_depth   CHECK (depth_km  IS NULL OR depth_km >= 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 5. SHELTERS  - emergency shelters / camps
-- ---------------------------------------------------------------------
CREATE TABLE shelters (
    shelter_id         INT          NOT NULL AUTO_INCREMENT,
    name               VARCHAR(100) NOT NULL,
    location_id        INT          NOT NULL,
    capacity           INT          NOT NULL,
    current_occupancy  INT          NOT NULL DEFAULT 0,
    contact_phone      VARCHAR(20)  NULL,
    status             ENUM('Open','Full','Closed') NOT NULL DEFAULT 'Open',
    CONSTRAINT pk_shelters          PRIMARY KEY (shelter_id),
    CONSTRAINT uq_shelters_name     UNIQUE (name),
    CONSTRAINT fk_shelters_location FOREIGN KEY (location_id)
        REFERENCES locations (location_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_shelters_capacity  CHECK (capacity > 0),
    CONSTRAINT chk_shelters_occupancy CHECK (current_occupancy BETWEEN 0 AND capacity)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 6. VICTIMS  - people affected by a disaster
-- ---------------------------------------------------------------------
CREATE TABLE victims (
    victim_id      INT          NOT NULL AUTO_INCREMENT,
    full_name      VARCHAR(100) NOT NULL,
    age            INT          NULL,
    gender         ENUM('Male','Female','Other') NULL,
    health_status  ENUM('Safe','Injured','Critical','Missing','Deceased')
                                NOT NULL DEFAULT 'Safe',
    disaster_id    INT          NOT NULL,
    shelter_id     INT          NULL,
    registered_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_victims          PRIMARY KEY (victim_id),
    CONSTRAINT fk_victims_disaster FOREIGN KEY (disaster_id)
        REFERENCES disasters (disaster_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_victims_shelter  FOREIGN KEY (shelter_id)
        REFERENCES shelters (shelter_id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT chk_victims_age     CHECK (age IS NULL OR age BETWEEN 0 AND 120)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 7. RESOURCES  - relief stock (food, water, medicine, ...)
-- ---------------------------------------------------------------------
CREATE TABLE resources (
    resource_id         INT           NOT NULL AUTO_INCREMENT,
    name                VARCHAR(100)  NOT NULL,
    category            ENUM('Food','Water','Medical','Shelter','Clothing','Equipment')
                                      NOT NULL,
    unit                VARCHAR(20)   NOT NULL DEFAULT 'piece',
    quantity_available  INT           NOT NULL DEFAULT 0,
    unit_cost           DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    CONSTRAINT pk_resources       PRIMARY KEY (resource_id),
    CONSTRAINT uq_resources_name  UNIQUE (name),
    CONSTRAINT chk_resources_qty  CHECK (quantity_available >= 0),
    CONSTRAINT chk_resources_cost CHECK (unit_cost >= 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 8. RESOURCE_ALLOCATIONS  - which resource was sent to which
--    disaster / shelter, how much, and by whom
-- ---------------------------------------------------------------------
CREATE TABLE resource_allocations (
    allocation_id  INT          NOT NULL AUTO_INCREMENT,
    resource_id    INT          NOT NULL,
    disaster_id    INT          NOT NULL,
    shelter_id     INT          NULL,
    quantity       INT          NOT NULL,
    allocated_by   INT          NULL,
    allocated_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    notes          VARCHAR(255) NULL,
    CONSTRAINT pk_allocations          PRIMARY KEY (allocation_id),
    CONSTRAINT fk_alloc_resource       FOREIGN KEY (resource_id)
        REFERENCES resources (resource_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_alloc_disaster       FOREIGN KEY (disaster_id)
        REFERENCES disasters (disaster_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_alloc_shelter        FOREIGN KEY (shelter_id)
        REFERENCES shelters (shelter_id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT fk_alloc_user           FOREIGN KEY (allocated_by)
        REFERENCES users (user_id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT chk_alloc_quantity      CHECK (quantity > 0)
) ENGINE = InnoDB;

-- ---------------------------------------------------------------------
-- 9. AUDIT_LOG  - filled automatically by triggers (Step 4)
-- ---------------------------------------------------------------------
CREATE TABLE audit_log (
    log_id      INT          NOT NULL AUTO_INCREMENT,
    table_name  VARCHAR(50)  NOT NULL,
    action      ENUM('INSERT','UPDATE','DELETE') NOT NULL,
    record_id   INT          NOT NULL,
    details     VARCHAR(255) NULL,
    changed_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_audit_log PRIMARY KEY (log_id)
) ENGINE = InnoDB;

-- Done. Check the result with:
SHOW TABLES;
