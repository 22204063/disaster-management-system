"""
Database connection layer - Disaster Management System (CMPE344)

All access to MySQL goes through this file. Every query uses
parameters (%s) so user input can never change the SQL (no SQL injection).

Connection settings come from environment variables (file .env when
running locally, or the cloud platform's variables when deployed).
"""
import os

import pymysql
from pymysql.cursors import DictCursor
from flask import g


def _setting(*names, default=None):
    """Return the first environment variable that is set (supports
    our own names and the names Railway uses for MySQL)."""
    for name in names:
        value = os.getenv(name)
        if value:
            return value
    return default


def get_db():
    """Open one connection per web request (re-used inside the request)."""
    if "db" not in g:
        g.db = pymysql.connect(
            host=_setting("DB_HOST", "MYSQLHOST", default="127.0.0.1"),
            port=int(_setting("DB_PORT", "MYSQLPORT", default="3306")),
            user=_setting("DB_USER", "MYSQLUSER", default="root"),
            password=_setting("DB_PASSWORD", "MYSQLPASSWORD", default=""),
            database=_setting("DB_NAME", "MYSQLDATABASE", default="disaster_management"),
            charset="utf8mb4",
            cursorclass=DictCursor,
            autocommit=True,
            connect_timeout=10,
        )
    return g.db


def close_db(_error=None):
    """Close the connection at the end of every request."""
    db = g.pop("db", None)
    if db is not None:
        db.close()


def query(sql, params=None):
    """Run a SELECT and return all rows as a list of dictionaries."""
    with get_db().cursor() as cur:
        cur.execute(sql, params or ())
        return cur.fetchall()


def query_one(sql, params=None):
    """Run a SELECT and return the first row (or None)."""
    rows = query(sql, params)
    return rows[0] if rows else None


def execute(sql, params=None):
    """Run INSERT / UPDATE / DELETE. Returns the new AUTO_INCREMENT id."""
    with get_db().cursor() as cur:
        cur.execute(sql, params or ())
        return cur.lastrowid


def call_procedure_with_out(call_sql, params, out_vars):
    """Call a stored procedure that has OUT parameters.

    Example:
        call_procedure_with_out(
            "CALL sp_close_disaster(%s, @msg)", [5], ["@msg"])
    Returns a dictionary such as {"@msg": "Disaster 5 closed."}
    """
    with get_db().cursor() as cur:
        cur.execute(call_sql, params)
        cur.execute("SELECT " + ", ".join(out_vars))
        return cur.fetchone()


def call_procedure_result_sets(call_sql, params):
    """Call a stored procedure that returns several result sets."""
    results = []
    with get_db().cursor() as cur:
        cur.execute(call_sql, params)
        while True:
            if cur.description:          # this part has rows
                results.append(cur.fetchall())
            if not cur.nextset():
                break
    return results
