"""Cooperative task claims for local agents. Local scheduling, without process isolation."""

from __future__ import annotations

import argparse
import json
import secrets
import sqlite3
import time
from pathlib import Path


def queue_path(project):
    project = project.resolve(strict=True)
    if not (project / "project.godot").is_file():
        raise ValueError("Select the directory containing project.godot")
    folder = project / ".godot" / "dcc_mcp_godot"
    db = folder / "tasks.sqlite3"
    if db.resolve() != db or db.is_symlink():
        raise ValueError("Task queue cannot use a link")
    folder.mkdir(parents=True, exist_ok=True)
    return db


def transact(
    db,
    action,
    *,
    title="",
    resource="project",
    owner="",
    token="",
    task=0,
    ttl=1800,
    note="",
    now=None,
):
    """Serialize claims. Never run arbitrary commands or save the lease secret in listings."""
    now = int(time.time()) if now is None else now
    if not 30 <= ttl <= 86400 or len(note) > 4000:
        raise ValueError("Use a lease of 30-86400 seconds and a note of at most 4000 characters")
    conn = sqlite3.connect(db, timeout=10)
    conn.row_factory = sqlite3.Row
    try:
        conn.execute("BEGIN IMMEDIATE")
        conn.execute("""CREATE TABLE IF NOT EXISTS tasks (
            id INTEGER PRIMARY KEY, title TEXT NOT NULL, resource TEXT NOT NULL,
            status TEXT NOT NULL, owner TEXT, lease TEXT, expires INTEGER,
            attempts INTEGER NOT NULL DEFAULT 0, note TEXT NOT NULL DEFAULT '')""")
        conn.execute(
            """UPDATE tasks SET status=CASE WHEN attempts>=3 THEN 'blocked' ELSE 'ready' END,
                     owner=NULL,lease=NULL,expires=NULL
                     WHERE status='running' AND expires<=?""",
            (now,),
        )
        if action == "add":
            if not title.strip() or len(title) > 500 or not resource.strip() or len(resource) > 128:
                raise ValueError("Provide a title and resource")
            task = conn.execute(
                "INSERT INTO tasks(title,resource,status) VALUES (?,?,'ready')",
                (title, resource.strip().casefold()),
            ).lastrowid
        elif action == "claim":
            if not owner.strip() or len(owner) > 100:
                raise ValueError("Missing or invalid agent")
            row = conn.execute("""SELECT id FROM tasks AS t WHERE status='ready' AND attempts<3
                AND NOT EXISTS(SELECT 1 FROM tasks AS active WHERE active.status='running'
                               AND active.resource=t.resource)
                ORDER BY attempts,id LIMIT 1""").fetchone()
            if row is None:
                conn.commit()
                return {"claimed": False}
            task = row["id"]
            token = secrets.token_urlsafe(24)
            conn.execute(
                """UPDATE tasks SET status='running',owner=?,lease=?,expires=?,
                            attempts=attempts+1 WHERE id=?""",
                (owner, token, now + ttl, task),
            )
        elif action in ("renew", "submit", "release"):
            if not token or (action == "submit" and not note.strip()):
                raise ValueError("Provide a current lease and evidence for submission")
            if action == "renew":
                changed = conn.execute(
                    """UPDATE tasks SET expires=?,note=CASE WHEN ?='' THEN note
                    ELSE ? END WHERE id=? AND status='running' AND lease=?""",
                    (now + ttl, note, note, task, token),
                )
            else:
                status = "review" if action == "submit" else "ready"
                changed = conn.execute(
                    """UPDATE tasks SET status=?,lease=NULL,expires=NULL,
                                      note=CASE WHEN ?='' THEN note ELSE ? END
                                      WHERE id=? AND status='running' AND lease=?""",
                    (status, note, note, task, token),
                )
            if not changed.rowcount:
                raise ValueError("Lease expired or belongs to another task")
        elif action in ("approve", "requeue"):
            status = "done" if action == "approve" else "ready"
            changed = conn.execute(
                """UPDATE tasks SET status=?,attempts=CASE WHEN ?='ready'
                THEN 0 ELSE attempts END WHERE id=? AND (status='review' OR
                (status='blocked' AND ?='ready') OR
                (status='ready' AND attempts>=3 AND ?='ready'))""",
                (status, status, task, status, status),
            )
            if not changed.rowcount:
                raise ValueError("Submission or blocked task required")
        elif action != "list":
            raise ValueError("Unknown task action")
        conn.execute("UPDATE tasks SET status='blocked' WHERE attempts>=3 AND status='ready'")
        query = "SELECT id,title,resource,status,owner,expires,attempts,note FROM tasks"
        if action == "list":
            result = {"tasks": [dict(row) for row in conn.execute(query + " ORDER BY id")]}
        else:
            result = dict(conn.execute(query + " WHERE id=?", (task,)).fetchone())
            if action == "claim":
                result.update(lease=token, claimed=True)
        conn.commit()
        return result
    finally:
        conn.close()


def main(argv=None):
    parser = argparse.ArgumentParser(prog="dcc-mcp-godot tasks")
    parser.add_argument("--project", type=Path, required=True)
    verbs = parser.add_subparsers(dest="action", required=True)
    verbs.add_parser("list")
    add = verbs.add_parser("add")
    add.add_argument("title")
    add.add_argument("--resource", default="project")
    claim = verbs.add_parser("claim")
    claim.add_argument("--owner", required=True)
    claim.add_argument("--ttl", type=int, default=1800)
    for name in ("submit", "release", "renew", "approve", "requeue"):
        sub = verbs.add_parser(name)
        sub.add_argument("task", type=int)
        if name in ("submit", "renew", "release"):
            sub.add_argument("--token", required=True)
            sub.add_argument("--note", default="")
        if name == "renew":
            sub.add_argument("--ttl", type=int, default=1800)
    args = vars(parser.parse_args(argv))
    try:
        print(json.dumps(transact(queue_path(args.pop("project")), **args)))
        return 0
    except (OSError, ValueError, sqlite3.Error) as exc:
        print(json.dumps({"error": str(exc)}))
        return 2
