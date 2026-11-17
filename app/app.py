import os

import psycopg
from flask import Flask, jsonify, request
from stats import compute_stats
from psycopg.rows import dict_row

app = Flask(__name__)

VALID_SEVERITIES = {"P1", "P2", "P3"}


def get_conn():
    return psycopg.connect(
        host=os.environ.get("DB_HOST", "localhost"),
        dbname=os.environ.get("DB_NAME", "incidents"),
        user=os.environ.get("DB_USER", "incident_app"),
        password=os.environ.get("DB_PASSWORD", ""),
        row_factory=dict_row,
    )


def serialize(row):
    return {
        key: (value.isoformat() if hasattr(value, "isoformat") else value)
        for key, value in row.items()
    }


@app.get("/health")
def health():
    return jsonify(status="ok"), 200


@app.post("/incidents")
def create_incident():
    data = request.get_json(silent=True) or {}
    title = str(data.get("title", "")).strip()
    severity = data.get("severity")
    if not title:
        return jsonify(error="title is required"), 400
    if severity not in VALID_SEVERITIES:
        return jsonify(error="severity must be P1, P2 or P3"), 400
    with get_conn() as conn:
        row = conn.execute(
            "INSERT INTO incidents (title, severity) VALUES (%s, %s) RETURNING *",
            (title, severity),
        ).fetchone()
    return jsonify(serialize(row)), 201


@app.get("/incidents")
def list_incidents():
    status = request.args.get("status")
    query = "SELECT * FROM incidents"
    params = ()
    if status:
        query += " WHERE status = %s"
        params = (status,)
    query += " ORDER BY id"
    with get_conn() as conn:
        rows = conn.execute(query, params).fetchall()
    return jsonify([serialize(r) for r in rows]), 200


@app.get("/incidents/<int:incident_id>")
def get_incident(incident_id):
    with get_conn() as conn:
        row = conn.execute(
            "SELECT * FROM incidents WHERE id = %s", (incident_id,)
        ).fetchone()
    if row is None:
        return jsonify(error="incident not found"), 404
    return jsonify(serialize(row)), 200


@app.post("/incidents/<int:incident_id>/acknowledge")
def acknowledge_incident(incident_id):
    with get_conn() as conn:
        row = conn.execute(
            "UPDATE incidents SET status = 'acknowledged', acknowledged_at = now() "
            "WHERE id = %s AND status = 'open' RETURNING *",
            (incident_id,),
        ).fetchone()
    if row is None:
        return jsonify(error="incident not found or not open"), 409
    return jsonify(serialize(row)), 200


@app.post("/incidents/<int:incident_id>/resolve")
def resolve_incident(incident_id):
    with get_conn() as conn:
        row = conn.execute(
            "UPDATE incidents SET status = 'resolved', resolved_at = now(), "
            "acknowledged_at = COALESCE(acknowledged_at, now()) "
            "WHERE id = %s AND status IN ('open', 'acknowledged') RETURNING *",
            (incident_id,),
        ).fetchone()
    if row is None:
        return jsonify(error="incident not found or already resolved"), 409
    return jsonify(serialize(row)), 200


@app.delete("/incidents/<int:incident_id>")
def delete_incident(incident_id):
    with get_conn() as conn:
        row = conn.execute(
            "DELETE FROM incidents WHERE id = %s RETURNING id", (incident_id,)
        ).fetchone()
    if row is None:
        return jsonify(error="incident not found"), 404
    return "", 204


@app.get("/stats")
def stats():
    with get_conn() as conn:
        rows = conn.execute("SELECT * FROM incidents").fetchall()
    return jsonify(compute_stats(rows)), 200