import html
import os

import pymysql
from flask import Flask, Response, redirect, request

APP_VERSION = os.environ.get("APP_VERSION", "v2")
STUDENT_ID = os.environ.get("STUDENT_ID", "unknown")
TEXT_COL = "content"     # v2 reads notes.content (v1 reads notes.body)
REQUIRED_SCHEMA = 2      # v2 pods refuse to be Ready unless schema_version == 2

app = Flask(__name__)


def run(sql, args=None):
    conn = pymysql.connect(
        host=os.environ.get("DB_HOST", "mysql"),
        user=os.environ["DB_USER"],
        password=os.environ["DB_PASSWORD"],
        database=os.environ["DB_NAME"],
        connect_timeout=3,
        autocommit=True,
    )
    try:
        with conn.cursor() as cur:
            cur.execute(sql, args)
            return cur.fetchall() if cur.description else None
    finally:
        conn.close()


def schema_version():
    """Read live from the database - never hardcoded."""
    rows = run("SELECT MAX(version) FROM schema_version")
    return int(rows[0][0]) if rows and rows[0][0] is not None else 0


@app.route("/healthz")
def healthz():
    return "ok", 200          # liveness: process is alive, no DB access


@app.route("/ready")
def ready():
    """Readiness gate: right schema version AND the column this version needs exists."""
    try:
        sv = schema_version()
        if sv != REQUIRED_SCHEMA:
            return f"schema v{sv} is not the schema required by app {APP_VERSION}", 503
        run(f"SELECT id, author, {TEXT_COL} FROM notes LIMIT 1")
        return "ready", 200
    except Exception as exc:
        return f"not ready: {exc}", 503


@app.route("/")
def index():
    try:
        sv = schema_version()
        rows = run(f"SELECT id, author, {TEXT_COL}, created_at FROM notes ORDER BY id")
    except Exception as exc:
        return Response(
            f"Served by {STUDENT_ID} - app {APP_VERSION} - schema ?\nERROR: {exc}\n",
            status=500, mimetype="text/plain")
    banner = f"Served by {STUDENT_ID} - app {APP_VERSION} - schema v{sv}"
    cells = []
    for r in rows:
        vals = ["NULL" if v is None else html.escape(str(v)) for v in r]
        cells.append("<tr>" + "".join(f"<td>{v}</td>" for v in vals) + "</tr>")
    page = f"""<h1>{banner}</h1>
<p>{len(rows)} notes</p>
<form method="post" action="/add">
  author <input name="author" value="instructor">
  text <input name="text"> <button>Add note</button>
</form>
<table border="1" cellpadding="4"><tr><th>id</th><th>author</th><th>{TEXT_COL}</th><th>created_at</th></tr>
{''.join(cells)}
</table>
"""
    return Response(f"<!doctype html><title>{banner}</title>\n{page}", mimetype="text/html")


@app.route("/add", methods=["POST"])
def add():
    author = (request.form.get("author") or "anonymous")[:64]
    text = request.form.get("text") or ""
    run(f"INSERT INTO notes (author, {TEXT_COL}) VALUES (%s, %s)", (author, text))
    return redirect("/", code=303)
