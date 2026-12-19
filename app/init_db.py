"""
Database installer - Disaster Management System (CMPE344)

Creates the whole database on any MySQL server (your own computer or the
cloud, e.g. Railway) by running, in order:
    database/01_schema.sql      tables, keys, constraints
    database/02_sample_data.sql sample data
    database/03_plsql.sql       functions, procedures, triggers

Connection settings are read from the .env file (DB_HOST, DB_PORT,
DB_USER, DB_PASSWORD) exactly like the web app.

Usage (inside the app folder, with the virtual environment active):
    python init_db.py            asks for confirmation first
    python init_db.py --yes      no question (for scripts)
"""
import argparse
import os
import sys
import time

import pymysql
from dotenv import load_dotenv

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPTS = ["01_schema.sql", "02_sample_data.sql", "03_plsql.sql"]


def setting(*names, default=None):
    for name in names:
        value = os.getenv(name)
        if value:
            return value
    return default


def split_statements(sql_text):
    """Split a .sql file into single statements.
    Understands the DELIMITER command used for procedures and triggers."""
    delimiter = ";"
    statements, buffer = [], []
    for line in sql_text.splitlines():
        stripped = line.strip()
        if not buffer and (not stripped or stripped.startswith("--")):
            continue                                   # empty line or comment
        if stripped.upper().startswith("DELIMITER "):
            delimiter = stripped.split(None, 1)[1].strip()
            continue
        buffer.append(line)
        if stripped.endswith(delimiter):
            statement = "\n".join(buffer).rstrip()
            statement = statement[: len(statement) - len(delimiter)].strip()
            if statement:
                statements.append(statement)
            buffer = []
    if "\n".join(buffer).strip():
        statements.append("\n".join(buffer).strip())
    return statements


def run_file(conn, path):
    with open(path, encoding="utf-8") as f:
        statements = split_statements(f.read())
    last_rows = None
    with conn.cursor() as cur:
        for number, statement in enumerate(statements, start=1):
            try:
                cur.execute(statement)
                if cur.description:
                    last_rows = cur.fetchall()
            except pymysql.MySQLError as e:
                first_line = statement.splitlines()[0][:80]
                raise SystemExit(f"\n  ERROR in {os.path.basename(path)}, statement {number} "
                                 f"('{first_line}...'):\n  {e.args[1] if len(e.args) > 1 else e}")
    return len(statements), last_rows


def main():
    parser = argparse.ArgumentParser(description="Create the Disaster Management database.")
    parser.add_argument("--yes", action="store_true", help="do not ask for confirmation")
    parser.add_argument("--sql-dir", default=os.path.join(HERE, "..", "database"),
                        help="folder that holds the .sql files (default: ../database)")
    args = parser.parse_args()
    load_dotenv(os.path.join(HERE, ".env"))

    host = setting("DB_HOST", "MYSQLHOST", default="127.0.0.1")
    port = int(setting("DB_PORT", "MYSQLPORT", default="3306"))
    user = setting("DB_USER", "MYSQLUSER", default="root")
    password = setting("DB_PASSWORD", "MYSQLPASSWORD", default="")
    sql_dir = os.path.abspath(args.sql_dir)

    missing = [s for s in SCRIPTS if not os.path.isfile(os.path.join(sql_dir, s))]
    if missing:
        raise SystemExit(f"Cannot find {', '.join(missing)} in {sql_dir}. Use --sql-dir to point to the database folder.")

    print(f"MySQL server : {host}:{port} (user {user})")
    print(f"SQL folder   : {sql_dir}")
    if not args.yes:
        answer = input("This DELETES and recreates all tables of 'disaster_management'. Type YES to continue: ")
        if answer.strip() != "YES":
            raise SystemExit("Cancelled. Nothing was changed.")

    try:
        conn = pymysql.connect(host=host, port=port, user=user, password=password, charset="utf8mb4",
                               autocommit=True, connect_timeout=15, cursorclass=pymysql.cursors.DictCursor)
    except pymysql.MySQLError as e:
        raise SystemExit(f"Cannot connect to MySQL: {e.args[1] if len(e.args) > 1 else e}\n"
                         "Check DB_HOST, DB_PORT, DB_USER and DB_PASSWORD in the .env file.")

    start = time.time()
    with conn:
        for script in SCRIPTS:
            count, rows = run_file(conn, os.path.join(sql_dir, script))
            print(f"  OK  {script:<20} {count:>3} statements")
        with conn.cursor() as cur:
            cur.execute("USE disaster_management")
            cur.execute("""SELECT
                (SELECT COUNT(*) FROM information_schema.TABLES   WHERE TABLE_SCHEMA = 'disaster_management' AND TABLE_TYPE = 'BASE TABLE') AS tables_,
                (SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = 'disaster_management') AS routines,
                (SELECT COUNT(*) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'disaster_management') AS triggers,
                (SELECT COUNT(*) FROM disasters) AS disasters,
                (SELECT COUNT(*) FROM victims) AS victims""")
            check = cur.fetchone()
    print(f"\nDone in {time.time() - start:.1f} s: {check['tables_']} tables, {check['routines']} functions/procedures, "
          f"{check['triggers']} triggers, {check['disasters']} disasters, {check['victims']} victims.")
    ok = (check["tables_"], check["routines"], check["triggers"]) == (9, 10, 11)
    print("Everything is in place." if ok else "WARNING: some objects are missing - check the messages above.")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
