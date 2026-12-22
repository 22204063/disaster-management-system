-- Run this script as root / DBA in MySQL Workbench or via mysql.exe
-- Replace every CHANGE_ME_... value with a strong password before running.
-- Never commit real passwords to Git.
USE disaster_management;

-- 1. Create accounts if missing, then sync passwords on re-runs
CREATE USER IF NOT EXISTS 'viewer_user'@'localhost' IDENTIFIED BY 'CHANGE_ME_VIEWER';
CREATE USER IF NOT EXISTS 'field_staff_user'@'localhost' IDENTIFIED BY 'CHANGE_ME_FIELD';
CREATE USER IF NOT EXISTS 'coordinator_user'@'localhost' IDENTIFIED BY 'CHANGE_ME_COORD';
CREATE USER IF NOT EXISTS 'admin_user'@'localhost' IDENTIFIED BY 'CHANGE_ME_ADMIN';

ALTER USER 'viewer_user'@'localhost' IDENTIFIED BY 'CHANGE_ME_VIEWER';
ALTER USER 'field_staff_user'@'localhost' IDENTIFIED BY 'CHANGE_ME_FIELD';
ALTER USER 'coordinator_user'@'localhost' IDENTIFIED BY 'CHANGE_ME_COORD';
ALTER USER 'admin_user'@'localhost' IDENTIFIED BY 'CHANGE_ME_ADMIN';

-- 2. Clear stale privileges so re-runs stay predictable
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'viewer_user'@'localhost';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'field_staff_user'@'localhost';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'coordinator_user'@'localhost';
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'admin_user'@'localhost';

-- 3. Viewer (role_id = 4): Read-only access to approved views
GRANT SELECT ON disaster_management.active_disasters TO 'viewer_user'@'localhost';
GRANT SELECT ON disaster_management.disaster_summary_by_location TO 'viewer_user'@'localhost';

-- 4. Field Staff (role_id = 3): View active disasters/resources, manage victims
GRANT SELECT ON disaster_management.active_disasters TO 'field_staff_user'@'localhost';
GRANT SELECT, INSERT, UPDATE ON disaster_management.victims TO 'field_staff_user'@'localhost';
GRANT SELECT ON disaster_management.resources TO 'field_staff_user'@'localhost';

-- 5. Coordinator (role_id = 2): Operational access to disaster data & summary view
GRANT SELECT, INSERT, UPDATE, DELETE ON disaster_management.disasters TO 'coordinator_user'@'localhost';
GRANT SELECT, INSERT, UPDATE, DELETE ON disaster_management.resources TO 'coordinator_user'@'localhost';
GRANT SELECT, INSERT, UPDATE ON disaster_management.victims TO 'coordinator_user'@'localhost';
GRANT SELECT ON disaster_management.disaster_summary_by_location TO 'coordinator_user'@'localhost';

-- 6. Admin (role_id = 1): Scoped database management + ability to grant privileges
GRANT SELECT, INSERT, UPDATE, DELETE, CREATE, ALTER, INDEX, CREATE VIEW
  ON disaster_management.* TO 'admin_user'@'localhost'
  WITH GRANT OPTION;

-- Apply changes
FLUSH PRIVILEGES;

