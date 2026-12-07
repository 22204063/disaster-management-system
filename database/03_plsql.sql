-- =====================================================================
--  DISASTER MANAGEMENT SYSTEM  -  CMPE344 Term Project
--  File   : 03_plsql.sql   (STEP 3 - STORED PROGRAMS)
--  DBMS   : MySQL 8.0+
--  Contents: 3 FUNCTIONS, 5 PROCEDURES, 11 TRIGGERS
--  Run AFTER 01_schema.sql and 02_sample_data.sql.
--  Safe to run again (every object is dropped first).
--  NOTE: if you re-run 01_schema.sql, run this file again too
--        (dropping a table also drops its triggers).
--
--  Seeding switch: 02_sample_data.sql sets @dms_seeding = 1 so the
--  triggers do not change stock / occupancy while sample data loads.
-- =====================================================================

USE disaster_management;

-- ---------------------------------------------------------------------
-- Drop old versions
-- ---------------------------------------------------------------------
DROP FUNCTION  IF EXISTS fn_shelter_occupancy_pct;
DROP FUNCTION  IF EXISTS fn_disaster_total_cost;
DROP FUNCTION  IF EXISTS fn_victim_count;
DROP PROCEDURE IF EXISTS sp_register_victim;
DROP PROCEDURE IF EXISTS sp_transfer_victim;
DROP PROCEDURE IF EXISTS sp_allocate_resource;
DROP PROCEDURE IF EXISTS sp_disaster_summary;
DROP PROCEDURE IF EXISTS sp_close_disaster;
DROP TRIGGER   IF EXISTS trg_victims_before_insert;
DROP TRIGGER   IF EXISTS trg_victims_after_insert;
DROP TRIGGER   IF EXISTS trg_victims_before_update;
DROP TRIGGER   IF EXISTS trg_victims_after_update;
DROP TRIGGER   IF EXISTS trg_victims_after_delete;
DROP TRIGGER   IF EXISTS trg_alloc_before_insert;
DROP TRIGGER   IF EXISTS trg_alloc_after_insert;
DROP TRIGGER   IF EXISTS trg_alloc_before_update;
DROP TRIGGER   IF EXISTS trg_alloc_after_update;
DROP TRIGGER   IF EXISTS trg_alloc_after_delete;
DROP TRIGGER   IF EXISTS trg_disasters_after_update;

DELIMITER $$

-- =====================================================================
--  FUNCTIONS
-- =====================================================================

-- F1. Occupancy percentage of a shelter (e.g. 84.00)
CREATE FUNCTION fn_shelter_occupancy_pct(p_shelter_id INT)
RETURNS DECIMAL(5,2)
READS SQL DATA
BEGIN
    DECLARE v_pct DECIMAL(5,2) DEFAULT NULL;
    SELECT ROUND(current_occupancy * 100 / capacity, 2)
      INTO v_pct
      FROM shelters
     WHERE shelter_id = p_shelter_id;
    RETURN v_pct;   -- NULL if the shelter does not exist
END$$

-- F2. Total cost (USD) of all resources allocated to a disaster
CREATE FUNCTION fn_disaster_total_cost(p_disaster_id INT)
RETURNS DECIMAL(14,2)
READS SQL DATA
BEGIN
    DECLARE v_total DECIMAL(14,2);
    SELECT IFNULL(SUM(a.quantity * r.unit_cost), 0)
      INTO v_total
      FROM resource_allocations a
      JOIN resources r ON r.resource_id = a.resource_id
     WHERE a.disaster_id = p_disaster_id;
    RETURN v_total;
END$$

-- F3. Number of victims of a disaster, optionally for one health status
--     (pass NULL as status to count all victims)
CREATE FUNCTION fn_victim_count(p_disaster_id INT, p_status VARCHAR(20))
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT;
    SELECT COUNT(*)
      INTO v_count
      FROM victims
     WHERE disaster_id = p_disaster_id
       AND (p_status IS NULL OR health_status = p_status);
    RETURN v_count;
END$$

-- =====================================================================
--  TRIGGERS ON VICTIMS  - keep shelter occupancy and status correct
-- =====================================================================

-- T1. Before a victim is registered: validate the shelter
CREATE TRIGGER trg_victims_before_insert
BEFORE INSERT ON victims
FOR EACH ROW
BEGIN
    DECLARE v_cap INT;
    DECLARE v_occ INT;
    DECLARE v_status VARCHAR(10);

    -- Missing or deceased people cannot be placed in a shelter
    IF NEW.health_status IN ('Missing', 'Deceased') THEN
        SET NEW.shelter_id = NULL;
    END IF;

    IF NEW.shelter_id IS NOT NULL AND IFNULL(@dms_seeding, 0) = 0 THEN
        SELECT capacity, current_occupancy, status
          INTO v_cap, v_occ, v_status
          FROM shelters
         WHERE shelter_id = NEW.shelter_id;

        IF v_status = 'Closed' THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'This shelter is closed. Choose another shelter.';
        END IF;
        IF v_occ >= v_cap THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'This shelter is full. Choose another shelter.';
        END IF;
    END IF;
END$$

-- T2. After a victim is registered: +1 occupancy, update status, audit
CREATE TRIGGER trg_victims_after_insert
AFTER INSERT ON victims
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) = 0 THEN
        IF NEW.shelter_id IS NOT NULL THEN
            -- MySQL evaluates SET from left to right, so the status uses
            -- the NEW occupancy value
            UPDATE shelters
               SET current_occupancy = current_occupancy + 1,
                   status = IF(current_occupancy >= capacity, 'Full', status)
             WHERE shelter_id = NEW.shelter_id;
        END IF;

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('victims', 'INSERT', NEW.victim_id,
                CONCAT('Registered ', NEW.full_name,
                       ' (', NEW.health_status, '), shelter ',
                       IFNULL(NEW.shelter_id, 'none')));
    END IF;
END$$

-- T3. Before a victim is updated: validate a NEW shelter
CREATE TRIGGER trg_victims_before_update
BEFORE UPDATE ON victims
FOR EACH ROW
BEGIN
    DECLARE v_cap INT;
    DECLARE v_occ INT;
    DECLARE v_status VARCHAR(10);

    IF NEW.health_status IN ('Missing', 'Deceased') THEN
        SET NEW.shelter_id = NULL;
    END IF;

    IF NEW.shelter_id IS NOT NULL
       AND NOT (NEW.shelter_id <=> OLD.shelter_id)
       AND IFNULL(@dms_seeding, 0) = 0 THEN
        SELECT capacity, current_occupancy, status
          INTO v_cap, v_occ, v_status
          FROM shelters
         WHERE shelter_id = NEW.shelter_id;

        IF v_status = 'Closed' THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'This shelter is closed. Choose another shelter.';
        END IF;
        IF v_occ >= v_cap THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'This shelter is full. Choose another shelter.';
        END IF;
    END IF;
END$$

-- T4. After a victim is updated: move occupancy between shelters, audit
CREATE TRIGGER trg_victims_after_update
AFTER UPDATE ON victims
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) = 0 THEN
        IF NOT (NEW.shelter_id <=> OLD.shelter_id) THEN
            IF OLD.shelter_id IS NOT NULL THEN
                UPDATE shelters
                   SET current_occupancy = GREATEST(current_occupancy - 1, 0),
                       status = IF(status = 'Full' AND current_occupancy < capacity, 'Open', status)
                 WHERE shelter_id = OLD.shelter_id;
            END IF;
            IF NEW.shelter_id IS NOT NULL THEN
                UPDATE shelters
                   SET current_occupancy = current_occupancy + 1,
                       status = IF(current_occupancy >= capacity, 'Full', status)
                 WHERE shelter_id = NEW.shelter_id;
            END IF;
        END IF;

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('victims', 'UPDATE', NEW.victim_id,
                CONCAT('Status ', OLD.health_status, ' -> ', NEW.health_status,
                       ', shelter ', IFNULL(OLD.shelter_id, 'none'),
                       ' -> ', IFNULL(NEW.shelter_id, 'none')));
    END IF;
END$$

-- T5. After a victim record is deleted: -1 occupancy, audit
CREATE TRIGGER trg_victims_after_delete
AFTER DELETE ON victims
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) = 0 THEN
        IF OLD.shelter_id IS NOT NULL THEN
            UPDATE shelters
               SET current_occupancy = GREATEST(current_occupancy - 1, 0),
                   status = IF(status = 'Full' AND current_occupancy < capacity, 'Open', status)
             WHERE shelter_id = OLD.shelter_id;
        END IF;

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('victims', 'DELETE', OLD.victim_id,
                CONCAT('Deleted record of ', OLD.full_name));
    END IF;
END$$

-- =====================================================================
--  TRIGGERS ON RESOURCE_ALLOCATIONS  - keep warehouse stock correct
-- =====================================================================

-- T6. Before an allocation: enough stock?
CREATE TRIGGER trg_alloc_before_insert
BEFORE INSERT ON resource_allocations
FOR EACH ROW
BEGIN
    DECLARE v_stock INT;
    IF IFNULL(@dms_seeding, 0) = 0 THEN
        SELECT quantity_available INTO v_stock
          FROM resources
         WHERE resource_id = NEW.resource_id;

        IF v_stock < NEW.quantity THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Not enough stock in the warehouse for this allocation.';
        END IF;
    END IF;
END$$

-- T7. After an allocation: deduct stock, audit
CREATE TRIGGER trg_alloc_after_insert
AFTER INSERT ON resource_allocations
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) = 0 THEN
        UPDATE resources
           SET quantity_available = quantity_available - NEW.quantity
         WHERE resource_id = NEW.resource_id;

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('resource_allocations', 'INSERT', NEW.allocation_id,
                CONCAT('Allocated ', NEW.quantity, ' of resource ', NEW.resource_id,
                       ' to disaster ', NEW.disaster_id));
    END IF;
END$$

-- T8. Before an allocation is changed: enough stock for the new amount?
CREATE TRIGGER trg_alloc_before_update
BEFORE UPDATE ON resource_allocations
FOR EACH ROW
BEGIN
    DECLARE v_stock INT;
    IF IFNULL(@dms_seeding, 0) = 0 THEN
        SELECT quantity_available INTO v_stock
          FROM resources
         WHERE resource_id = NEW.resource_id;

        -- If it is the same resource, the old quantity goes back first
        IF NEW.resource_id = OLD.resource_id THEN
            SET v_stock = v_stock + OLD.quantity;
        END IF;

        IF v_stock < NEW.quantity THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Not enough stock in the warehouse for this allocation.';
        END IF;
    END IF;
END$$

-- T9. After an allocation is changed: return old amount, deduct new, audit
CREATE TRIGGER trg_alloc_after_update
AFTER UPDATE ON resource_allocations
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) = 0 THEN
        UPDATE resources
           SET quantity_available = quantity_available + OLD.quantity
         WHERE resource_id = OLD.resource_id;
        UPDATE resources
           SET quantity_available = quantity_available - NEW.quantity
         WHERE resource_id = NEW.resource_id;

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('resource_allocations', 'UPDATE', NEW.allocation_id,
                CONCAT('Quantity ', OLD.quantity, ' -> ', NEW.quantity,
                       ', resource ', OLD.resource_id, ' -> ', NEW.resource_id));
    END IF;
END$$

-- T10. After an allocation is cancelled: return stock, audit
CREATE TRIGGER trg_alloc_after_delete
AFTER DELETE ON resource_allocations
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) = 0 THEN
        UPDATE resources
           SET quantity_available = quantity_available + OLD.quantity
         WHERE resource_id = OLD.resource_id;

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('resource_allocations', 'DELETE', OLD.allocation_id,
                CONCAT('Cancelled allocation; ', OLD.quantity,
                       ' returned to resource ', OLD.resource_id));
    END IF;
END$$

-- T11. Audit every change of a disaster's status or severity
CREATE TRIGGER trg_disasters_after_update
AFTER UPDATE ON disasters
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) = 0
       AND (NEW.status <> OLD.status OR NEW.severity <> OLD.severity) THEN
        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('disasters', 'UPDATE', NEW.disaster_id,
                CONCAT('Status ', OLD.status, ' -> ', NEW.status,
                       ', severity ', OLD.severity, ' -> ', NEW.severity));
    END IF;
END$$

-- =====================================================================
--  PROCEDURES  (return a friendly message instead of crashing)
-- =====================================================================

-- P1. Register a victim (the triggers check the shelter and update it)
CREATE PROCEDURE sp_register_victim(
    IN  p_full_name     VARCHAR(100),
    IN  p_age           INT,
    IN  p_gender        VARCHAR(10),
    IN  p_health_status VARCHAR(20),
    IN  p_disaster_id   INT,
    IN  p_shelter_id    INT,
    OUT p_victim_id     INT,
    OUT p_message       VARCHAR(255)
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 p_message = MESSAGE_TEXT;
        ROLLBACK;
        SET p_victim_id = NULL;
        SET p_message = CONCAT('ERROR: ', p_message);
    END;

    START TRANSACTION;
        INSERT INTO victims (full_name, age, gender, health_status, disaster_id, shelter_id)
        VALUES (p_full_name, p_age, p_gender, IFNULL(p_health_status, 'Safe'),
                p_disaster_id, p_shelter_id);
        SET p_victim_id = LAST_INSERT_ID();
    COMMIT;
    SET p_message = CONCAT('Victim registered with ID ', p_victim_id);
END$$

-- P2. Move a victim to another shelter
CREATE PROCEDURE sp_transfer_victim(
    IN  p_victim_id     INT,
    IN  p_new_shelter   INT,
    OUT p_message       VARCHAR(255)
)
BEGIN
    DECLARE v_exists INT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 p_message = MESSAGE_TEXT;
        ROLLBACK;
        SET p_message = CONCAT('ERROR: ', p_message);
    END;

    SELECT COUNT(*) INTO v_exists FROM victims WHERE victim_id = p_victim_id;
    IF v_exists = 0 THEN
        SET p_message = 'ERROR: Victim not found.';
    ELSE
        START TRANSACTION;
            UPDATE victims SET shelter_id = p_new_shelter WHERE victim_id = p_victim_id;
        COMMIT;
        SET p_message = CONCAT('Victim ', p_victim_id, ' moved to shelter ', p_new_shelter);
    END IF;
END$$

-- P3. Allocate a resource (the triggers check and deduct stock)
CREATE PROCEDURE sp_allocate_resource(
    IN  p_resource_id   INT,
    IN  p_disaster_id   INT,
    IN  p_shelter_id    INT,
    IN  p_quantity      INT,
    IN  p_user_id       INT,
    IN  p_notes         VARCHAR(255),
    OUT p_allocation_id INT,
    OUT p_message       VARCHAR(255)
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 p_message = MESSAGE_TEXT;
        ROLLBACK;
        SET p_allocation_id = NULL;
        SET p_message = CONCAT('ERROR: ', p_message);
    END;

    START TRANSACTION;
        INSERT INTO resource_allocations
               (resource_id, disaster_id, shelter_id, quantity, allocated_by, notes)
        VALUES (p_resource_id, p_disaster_id, p_shelter_id, p_quantity, p_user_id, p_notes);
        SET p_allocation_id = LAST_INSERT_ID();
    COMMIT;
    SET p_message = CONCAT('Allocation created with ID ', p_allocation_id);
END$$

-- P4. Management summary of one disaster (returns 3 result sets)
CREATE PROCEDURE sp_disaster_summary(IN p_disaster_id INT)
BEGIN
    -- 1) Disaster details
    SELECT d.disaster_id, d.title, d.disaster_type, d.magnitude, d.severity, d.status,
           CONCAT(l.province, IFNULL(CONCAT(' / ', l.district), '')) AS location,
           d.started_at,
           fn_victim_count(d.disaster_id, NULL)   AS total_victims,
           fn_disaster_total_cost(d.disaster_id)  AS total_aid_cost_usd
      FROM disasters d
      JOIN locations l ON l.location_id = d.location_id
     WHERE d.disaster_id = p_disaster_id;

    -- 2) Victims by health status
    SELECT health_status, COUNT(*) AS victims
      FROM victims
     WHERE disaster_id = p_disaster_id
     GROUP BY health_status
     ORDER BY victims DESC;

    -- 3) Resources sent, by category
    SELECT r.category,
           SUM(a.quantity)               AS total_quantity,
           SUM(a.quantity * r.unit_cost) AS total_cost_usd
      FROM resource_allocations a
      JOIN resources r ON r.resource_id = a.resource_id
     WHERE a.disaster_id = p_disaster_id
     GROUP BY r.category
     ORDER BY total_cost_usd DESC;
END$$

-- P5. Close a disaster (status Resolved + end time)
CREATE PROCEDURE sp_close_disaster(
    IN  p_disaster_id INT,
    OUT p_message     VARCHAR(255)
)
BEGIN
    DECLARE v_status VARCHAR(20) DEFAULT NULL;

    SELECT status INTO v_status FROM disasters WHERE disaster_id = p_disaster_id;

    IF v_status IS NULL THEN
        SET p_message = 'ERROR: Disaster not found.';
    ELSEIF v_status = 'Resolved' THEN
        SET p_message = 'Disaster is already resolved.';
    ELSE
        UPDATE disasters
           SET status   = 'Resolved',
               ended_at = GREATEST(IFNULL(ended_at, NOW()), started_at)
         WHERE disaster_id = p_disaster_id;
        SET p_message = CONCAT('Disaster ', p_disaster_id, ' closed.');
    END IF;
END$$

DELIMITER ;

-- Check: list everything that was created
SELECT ROUTINE_TYPE AS object_type, ROUTINE_NAME AS name
  FROM information_schema.ROUTINES
 WHERE ROUTINE_SCHEMA = 'disaster_management'
UNION ALL
SELECT 'TRIGGER', TRIGGER_NAME
  FROM information_schema.TRIGGERS
 WHERE TRIGGER_SCHEMA = 'disaster_management'
ORDER BY object_type, name;
