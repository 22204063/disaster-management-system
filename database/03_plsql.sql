
-- ============================================================
-- DISASTER MANAGEMENT SYSTEM
-- CMPE344 - Database Management Systems and Programming II
-- Member 2: Functions, Procedures and Triggers
-- DBMS: MySQL 8.0+
-- ============================================================

USE disaster_management;

-- ============================================================
-- SECTION 1: STORED FUNCTIONS
-- ============================================================

DELIMITER $$

-- ------------------------------------------------------------
-- FUNCTION 1: fn_shelter_occupancy_pct
-- Calculates shelter occupancy percentage.
-- Returns NULL if the shelter does not exist.
-- ------------------------------------------------------------

DROP FUNCTION IF EXISTS fn_shelter_occupancy_pct$$

CREATE FUNCTION fn_shelter_occupancy_pct(
    p_shelter_id INT
)
RETURNS DECIMAL(5,2)
READS SQL DATA
RETURN (
    SELECT ROUND(
        current_occupancy * 100.0 / capacity,
        2
    )
    FROM shelters
    WHERE shelter_id = p_shelter_id
    LIMIT 1
)$$


-- ------------------------------------------------------------
-- FUNCTION 2: fn_disaster_total_cost
-- Calculates total cost of resources allocated to a disaster.
-- Returns 0 if no allocations exist.
-- ------------------------------------------------------------

DROP FUNCTION IF EXISTS fn_disaster_total_cost$$

CREATE FUNCTION fn_disaster_total_cost(
    p_disaster_id INT
)
RETURNS DECIMAL(14,2)
READS SQL DATA
BEGIN
    RETURN (
        SELECT COALESCE(
            SUM(ra.quantity * r.unit_cost),
            0.00
        )
        FROM resource_allocations ra
        INNER JOIN resources r
            ON ra.resource_id = r.resource_id
        WHERE ra.disaster_id = p_disaster_id
    );
END$$


-- ------------------------------------------------------------
-- FUNCTION 3: fn_victim_count
-- Counts victims of a specific disaster.
-- If p_status is NULL, counts all victims.
-- Otherwise, counts only victims with the given health status.
-- ------------------------------------------------------------

DROP FUNCTION IF EXISTS fn_victim_count$$

CREATE FUNCTION fn_victim_count(
    p_disaster_id INT,
    p_status VARCHAR(20)
)
RETURNS INT
READS SQL DATA
BEGIN
    RETURN (
        SELECT COUNT(*)
        FROM victims
        WHERE disaster_id = p_disaster_id
          AND (
              p_status IS NULL
              OR health_status = p_status
          )
    );
END$$


-- ============================================================
-- SECTION 2: VICTIM TRIGGERS
-- ============================================================

-- TRIGGER 1: Validate victim before insertion

DROP TRIGGER IF EXISTS trg_victims_before_insert$$

CREATE TRIGGER trg_victims_before_insert
BEFORE INSERT ON victims
FOR EACH ROW
BEGIN
    DECLARE v_status VARCHAR(20);
    DECLARE v_occupancy INT;
    DECLARE v_capacity INT;

    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        IF NEW.health_status IN ('Missing', 'Deceased') THEN
            SET NEW.shelter_id = NULL;
        END IF;

        IF NEW.shelter_id IS NOT NULL THEN

            SELECT status, current_occupancy, capacity
            INTO v_status, v_occupancy, v_capacity
            FROM shelters
            WHERE shelter_id = NEW.shelter_id;

            IF v_status = 'Closed' THEN
                SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT =
                'This shelter is closed. Choose another shelter.';
            END IF;

            IF v_occupancy >= v_capacity THEN
                SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT =
                'This shelter is full. Choose another shelter.';
            END IF;

        END IF;

    END IF;
END$$



-- TRIGGER 2: Update shelter occupancy after victim insertion

DROP TRIGGER IF EXISTS trg_victims_after_insert$$

CREATE TRIGGER trg_victims_after_insert
AFTER INSERT ON victims
FOR EACH ROW
BEGIN

    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        IF NEW.shelter_id IS NOT NULL THEN

            UPDATE shelters
            SET status = CASE
                WHEN current_occupancy + 1 >= capacity
                THEN 'Full'
                ELSE status
            END,
            current_occupancy = current_occupancy + 1
            WHERE shelter_id = NEW.shelter_id;

        END IF;

        INSERT INTO audit_log
            (table_name, action, record_id, details)
        VALUES
            ('victims', 'INSERT', NEW.victim_id,
             CONCAT('Victim registered: ', NEW.full_name));

    END IF;

END$$


-- ============================================================
-- TRIGGER 3: Validate shelter before victim update
-- ============================================================

DROP TRIGGER IF EXISTS trg_victims_before_update$$

CREATE TRIGGER trg_victims_before_update
BEFORE UPDATE ON victims
FOR EACH ROW
BEGIN
    DECLARE v_status VARCHAR(20);
    DECLARE v_occupancy INT;
    DECLARE v_capacity INT;

    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        IF NOT (NEW.shelter_id <=> OLD.shelter_id) THEN

            IF NEW.health_status IN ('Missing', 'Deceased') THEN
                SET NEW.shelter_id = NULL;
            END IF;

            IF NEW.shelter_id IS NOT NULL THEN

                SELECT status, current_occupancy, capacity
                INTO v_status, v_occupancy, v_capacity
                FROM shelters
                WHERE shelter_id = NEW.shelter_id;

                IF v_status = 'Closed' THEN
                    SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT =
                    'This shelter is closed. Choose another shelter.';
                END IF;

                IF v_occupancy >= v_capacity THEN
                    SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT =
                    'This shelter is full. Choose another shelter.';
                END IF;

            END IF;

        END IF;

    END IF;
END$$



-- ============================================================
-- TRIGGER 4: Update shelter occupancy after victim update
-- ============================================================

DROP TRIGGER IF EXISTS trg_victims_after_update$$

CREATE TRIGGER trg_victims_after_update
AFTER UPDATE ON victims
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        IF NOT (NEW.shelter_id <=> OLD.shelter_id) THEN

            -- Decrease old shelter occupancy
            IF OLD.shelter_id IS NOT NULL THEN
                UPDATE shelters
                SET current_occupancy = current_occupancy - 1,
                    status = CASE
                        WHEN status = 'Full' THEN 'Open'
                        ELSE status
                    END
                WHERE shelter_id = OLD.shelter_id;
            END IF;

            -- Increase new shelter occupancy
            IF NEW.shelter_id IS NOT NULL THEN
                UPDATE shelters
                SET current_occupancy = current_occupancy + 1,
                    status = CASE
                        WHEN current_occupancy + 1 >= capacity
                        THEN 'Full'
                        ELSE status
                    END
                WHERE shelter_id = NEW.shelter_id;
            END IF;

            -- Record the change
            INSERT INTO audit_log
                (table_name, action, record_id, details)
            VALUES
                ('victims', 'UPDATE', NEW.victim_id,
                 CONCAT('Shelter changed from ',
                    COALESCE(OLD.shelter_id, 'NULL'),
                    ' to ',
                    COALESCE(NEW.shelter_id, 'NULL')));

        END IF;

    END IF;
END$$



-- ============================================================
-- TRIGGER 5: Update shelter occupancy after victim deletion
-- ============================================================

DROP TRIGGER IF EXISTS trg_victims_after_delete$$

CREATE TRIGGER trg_victims_after_delete
AFTER DELETE ON victims
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        -- Decrease occupancy of the previous shelter
        IF OLD.shelter_id IS NOT NULL THEN

            UPDATE shelters
            SET current_occupancy =
                    GREATEST(current_occupancy - 1, 0),
                status = CASE
                    WHEN status = 'Full' THEN 'Open'
                    ELSE status
                END
            WHERE shelter_id = OLD.shelter_id;

        END IF;

        -- Record deletion in audit log
        INSERT INTO audit_log
            (table_name, action, record_id, details)
        VALUES
            ('victims', 'DELETE', OLD.victim_id,
             CONCAT('Victim deleted: ', OLD.full_name));

    END IF;
END$$


-- ============================================================
-- TRIGGER 6: Check resource stock before allocation
-- ============================================================

DROP TRIGGER IF EXISTS trg_alloc_before_insert$$

CREATE TRIGGER trg_alloc_before_insert
BEFORE INSERT ON resource_allocations
FOR EACH ROW
BEGIN
    DECLARE v_available INT;

    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        SELECT quantity_available
        INTO v_available
        FROM resources
        WHERE resource_id = NEW.resource_id;

        IF v_available < NEW.quantity THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
            'Not enough stock in the warehouse for this allocation.';
        END IF;

    END IF;
END$$



-- ============================================================
-- TRIGGER 7: Update stock after resource allocation
-- ============================================================

DROP TRIGGER IF EXISTS trg_alloc_after_insert$$

CREATE TRIGGER trg_alloc_after_insert
AFTER INSERT ON resource_allocations
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        UPDATE resources
        SET quantity_available = quantity_available - NEW.quantity
        WHERE resource_id = NEW.resource_id;

        INSERT INTO audit_log
            (table_name, action, record_id, details)
        VALUES
            ('resource_allocations', 'INSERT',
             NEW.allocation_id,
             CONCAT('Allocated ', NEW.quantity,
                    ' units of resource ', NEW.resource_id));

    END IF;
END$$



-- ============================================================
-- TRIGGER 8: Check stock before allocation update
-- ============================================================

DROP TRIGGER IF EXISTS trg_alloc_before_update$$

CREATE TRIGGER trg_alloc_before_update
BEFORE UPDATE ON resource_allocations
FOR EACH ROW
BEGIN
    DECLARE v_available INT;

    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        SELECT quantity_available
        INTO v_available
        FROM resources
        WHERE resource_id = NEW.resource_id;

        IF NEW.resource_id = OLD.resource_id THEN
            SET v_available = v_available + OLD.quantity;
        END IF;

        IF v_available < NEW.quantity THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
            'Not enough stock in the warehouse for this allocation.';
        END IF;

    END IF;
END$$



-- ============================================================
-- TRIGGER 9: Update stock after allocation update
-- ============================================================

DROP TRIGGER IF EXISTS trg_alloc_after_update$$

CREATE TRIGGER trg_alloc_after_update
AFTER UPDATE ON resource_allocations
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        -- Return the old quantity
        UPDATE resources
        SET quantity_available = quantity_available + OLD.quantity
        WHERE resource_id = OLD.resource_id;

        -- Deduct the new quantity
        UPDATE resources
        SET quantity_available = quantity_available - NEW.quantity
        WHERE resource_id = NEW.resource_id;

        INSERT INTO audit_log
            (table_name, action, record_id, details)
        VALUES
            ('resource_allocations', 'UPDATE',
             NEW.allocation_id,
             CONCAT('Allocation updated: old quantity ',
                    OLD.quantity, ', new quantity ',
                    NEW.quantity));

    END IF;
END$$



-- ============================================================
-- TRIGGER 10: Return stock after allocation deletion
-- ============================================================

DROP TRIGGER IF EXISTS trg_alloc_after_delete$$

CREATE TRIGGER trg_alloc_after_delete
AFTER DELETE ON resource_allocations
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        UPDATE resources
        SET quantity_available = quantity_available + OLD.quantity
        WHERE resource_id = OLD.resource_id;

        INSERT INTO audit_log
            (table_name, action, record_id, details)
        VALUES
            ('resource_allocations', 'DELETE',
             OLD.allocation_id,
             CONCAT('Allocation deleted. Returned ',
                    OLD.quantity, ' units of resource ',
                    OLD.resource_id));

    END IF;
END$$



-- ============================================================
-- TRIGGER 11: Audit disaster status and severity changes
-- ============================================================

DROP TRIGGER IF EXISTS trg_disasters_after_update$$

CREATE TRIGGER trg_disasters_after_update
AFTER UPDATE ON disasters
FOR EACH ROW
BEGIN
    IF IFNULL(@dms_seeding, 0) <> 1 THEN

        IF NOT (OLD.status <=> NEW.status)
           OR NOT (OLD.severity <=> NEW.severity) THEN

            INSERT INTO audit_log
                (table_name, action, record_id, details)
            VALUES
                ('disasters', 'UPDATE',
                 NEW.disaster_id,
                 CONCAT(
                    'Status: ', OLD.status, ' -> ', NEW.status,
                    '; Severity: ', OLD.severity, ' -> ', NEW.severity
                 ));

        END IF;

    END IF;
END$$


DROP PROCEDURE IF EXISTS sp_register_victim$$

CREATE PROCEDURE sp_register_victim(
    IN p_full_name VARCHAR(100),
    IN p_age INT,
    IN p_gender VARCHAR(10),
    IN p_health_status VARCHAR(20),
    IN p_disaster_id INT,
    IN p_shelter_id INT,
    OUT p_victim_id INT,
    OUT p_message VARCHAR(255)
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_victim_id = NULL;
        GET DIAGNOSTICS CONDITION 1
            @error_text = MESSAGE_TEXT;
        SET p_message = CONCAT('ERROR: ', @error_text);
    END;

    SET p_victim_id = NULL;
    SET p_message = NULL;

    START TRANSACTION;

    INSERT INTO victims (
        full_name,
        age,
        gender,
        health_status,
        disaster_id,
        shelter_id
    )
    VALUES (
        p_full_name,
        p_age,
        p_gender,
        p_health_status,
        p_disaster_id,
        p_shelter_id
    );

    SET p_victim_id = LAST_INSERT_ID();

    COMMIT;

    SET p_message = CONCAT(
        'Victim registered with ID ',
        p_victim_id
    );
END$$


DROP PROCEDURE IF EXISTS sp_transfer_victim$$

CREATE PROCEDURE sp_transfer_victim(
    IN p_victim_id INT,
    IN p_new_shelter INT,
    OUT p_message VARCHAR(255)
)
BEGIN
    DECLARE v_victim_exists INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        GET DIAGNOSTICS CONDITION 1
            @error_text = MESSAGE_TEXT;
        SET p_message = CONCAT('ERROR: ', @error_text);
    END;

    SET p_message = NULL;

    START TRANSACTION;

    SELECT COUNT(*)
    INTO v_victim_exists
    FROM victims
    WHERE victim_id = p_victim_id;

    IF v_victim_exists = 0 THEN
        ROLLBACK;
        SET p_message = 'ERROR: Victim not found.';
    ELSE
        UPDATE victims
        SET shelter_id = p_new_shelter
        WHERE victim_id = p_victim_id;

        COMMIT;

        SET p_message = CONCAT(
            'Victim ',
            p_victim_id,
            ' moved to shelter ',
            p_new_shelter
        );
    END IF;
END$$

DROP PROCEDURE IF EXISTS sp_allocate_resource$$

CREATE PROCEDURE sp_allocate_resource(
    IN p_resource_id INT,
    IN p_disaster_id INT,
    IN p_shelter_id INT,
    IN p_quantity INT,
    IN p_user_id INT,
    IN p_notes VARCHAR(255),
    OUT p_allocation_id INT,
    OUT p_message VARCHAR(255)
)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_allocation_id = NULL;
        GET DIAGNOSTICS CONDITION 1
            @error_text = MESSAGE_TEXT;
        SET p_message = CONCAT('ERROR: ', @error_text);
    END;

    SET p_allocation_id = NULL;
    SET p_message = NULL;

    START TRANSACTION;

    INSERT INTO resource_allocations (
        resource_id,
        disaster_id,
        shelter_id,
        quantity,
        allocated_by,
        notes
    )
    VALUES (
        p_resource_id,
        p_disaster_id,
        p_shelter_id,
        p_quantity,
        p_user_id,
        p_notes
    );

    SET p_allocation_id = LAST_INSERT_ID();

    COMMIT;

    SET p_message = CONCAT(
        'Allocation created with ID ',
        p_allocation_id
    );
END$$

DROP PROCEDURE IF EXISTS sp_disaster_summary$$

CREATE PROCEDURE sp_disaster_summary(
    IN p_disaster_id INT
)
BEGIN
    -- RESULT SET 1: Disaster overview
    SELECT
        d.disaster_id,
        d.title,
        d.disaster_type,
        d.severity,
        d.status,
        l.country,
        l.province,
        l.district,
        fn_victim_count(d.disaster_id, NULL) AS total_victims,
        fn_disaster_total_cost(d.disaster_id) AS total_aid_cost_usd
    FROM disasters d
    INNER JOIN locations l
        ON d.location_id = l.location_id
    WHERE d.disaster_id = p_disaster_id;

    -- RESULT SET 2: Victims grouped by health status
    SELECT
        health_status,
        COUNT(*) AS victim_count
    FROM victims
    WHERE disaster_id = p_disaster_id
    GROUP BY health_status
    ORDER BY health_status;

    -- RESULT SET 3: Aid grouped by resource category
    SELECT
        r.category,
        SUM(ra.quantity) AS total_quantity,
        SUM(ra.quantity * r.unit_cost) AS total_cost
    FROM resource_allocations ra
    INNER JOIN resources r
        ON ra.resource_id = r.resource_id
    WHERE ra.disaster_id = p_disaster_id
    GROUP BY r.category
    ORDER BY r.category;
END$$

DROP PROCEDURE IF EXISTS sp_close_disaster$$

CREATE PROCEDURE sp_close_disaster(
    IN p_disaster_id INT,
    OUT p_message VARCHAR(255)
)
BEGIN
    DECLARE v_exists INT DEFAULT 0;
    DECLARE v_status VARCHAR(20);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        GET DIAGNOSTICS CONDITION 1
            @error_text = MESSAGE_TEXT;
        SET p_message = CONCAT('ERROR: ', @error_text);
    END;

    SET p_message = NULL;

    START TRANSACTION;

    SELECT COUNT(*)
    INTO v_exists
    FROM disasters
    WHERE disaster_id = p_disaster_id;

    IF v_exists = 0 THEN
        ROLLBACK;
        SET p_message = 'ERROR: Disaster not found.';
    ELSE
        SELECT status
        INTO v_status
        FROM disasters
        WHERE disaster_id = p_disaster_id;

        IF v_status = 'Resolved' THEN
            ROLLBACK;
            SET p_message = 'Disaster is already resolved.';
        ELSE
            UPDATE disasters
            SET
                status = 'Resolved',
                ended_at = COALESCE(ended_at, NOW())
            WHERE disaster_id = p_disaster_id;

            COMMIT;

            SET p_message = CONCAT(
                'Disaster ',
                p_disaster_id,
                ' closed.'
            );
        END IF;
    END IF;
END$$
DELIMITER ;











