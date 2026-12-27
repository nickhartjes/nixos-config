#!/usr/bin/env python3
"""Write Hartzner's public status.json from the Beszel hub's database.

Reads Beszel 0.21.2's PocketBase SQLite file read-only and keeps only the
allowlisted hosts and the fields of the nickhartjes.nl "Live status contract":

  {"version": 1, "lab": "hartzner", "generatedAt": "...Z",
   "hosts": [{"id", "online", "lastSeen", "uptimeSeconds", "cpuPercent",
              "memPercent", "cpu24h"}]}

Tables used: systems(name, status, info, updated) and
system_stats(system, stats, type, created). Beszel keeps type '20m' rollups for
24 hours; cpu24h is their mean per UTC hour, oldest first.

Any error exits non-zero before the output is touched, so a stale but valid
file stays in place and the site shows it as stale.
"""

import argparse
import json
import math
import os
import sqlite3
import tempfile
from collections import defaultdict
from datetime import datetime, timedelta, timezone

STATS_TYPE = "20m"
HOURS = 24


def _parse_pb(ts):
    """PocketBase stores 'YYYY-MM-DD HH:MM:SS.sssZ'."""
    if not isinstance(ts, str) or not ts:
        return None
    try:
        dt = datetime.fromisoformat(ts.replace(" ", "T").replace("Z", "+00:00"))
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def _iso(dt):
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ") if dt else None


def _pb_format(dt):
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%d %H:%M:%S.000Z")


def _num(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    if not math.isfinite(value):
        return None
    return value


def _pct(value):
    value = _num(value)
    return None if value is None else round(float(value), 1)


def _json_obj(text):
    try:
        value = json.loads(text) if isinstance(text, str) else None
    except ValueError:
        return {}
    return value if isinstance(value, dict) else {}


def _empty(host_id):
    return {
        "id": host_id,
        "online": None,
        "lastSeen": None,
        "uptimeSeconds": None,
        "cpuPercent": None,
        "memPercent": None,
        "cpu24h": [],
    }


def build_status(db_path, allow, now):
    """Return the status document for the hosts in `allow`, in that order."""
    # mode=ro: never create or write the hub's database.
    db = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    try:
        marks = ",".join("?" * len(allow))
        systems = db.execute(
            f"SELECT id, name, status, info, updated FROM systems WHERE name IN ({marks})",
            list(allow),
        ).fetchall()
        ids = {sid: name for sid, name, *_ in systems}
        cutoff = _pb_format(now - timedelta(hours=HOURS))
        stats = []
        if ids:
            id_marks = ",".join("?" * len(ids))
            stats = db.execute(
                "SELECT system, stats, created FROM system_stats"
                f" WHERE type = ? AND created >= ? AND system IN ({id_marks})",
                [STATS_TYPE, cutoff, *ids],
            ).fetchall()
    finally:
        db.close()

    buckets = defaultdict(lambda: defaultdict(list))
    for sid, raw, created in stats:
        cpu = _num(_json_obj(raw).get("cpu"))
        at = _parse_pb(created)
        if cpu is None or at is None:
            continue
        buckets[ids[sid]][at.replace(minute=0, second=0, microsecond=0)].append(cpu)

    hosts = {h: _empty(h) for h in allow}
    for _sid, name, status, info_text, updated in systems:
        host = hosts[name]
        host["online"] = {"up": True, "down": False}.get(status)
        host["lastSeen"] = _iso(_parse_pb(updated))
        if host["online"]:
            info = _json_obj(info_text)
            uptime = _num(info.get("u"))
            host["uptimeSeconds"] = None if uptime is None else int(uptime)
            host["cpuPercent"] = _pct(info.get("cpu"))
            host["memPercent"] = _pct(info.get("mp"))
        hours = sorted(buckets[name].items())[-HOURS:]
        host["cpu24h"] = [round(sum(v) / len(v), 1) for _, v in hours]

    return {
        "version": 1,
        "lab": "hartzner",
        "generatedAt": _iso(now),
        "hosts": [hosts[h] for h in allow],
    }


def write_atomic(path, document):
    directory = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(prefix=".status.", dir=directory)
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(document, f, separators=(",", ":"))
            f.write("\n")
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--db", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--host", action="append", required=True, dest="hosts")
    args = parser.parse_args()
    document = build_status(args.db, args.hosts, datetime.now(timezone.utc))
    write_atomic(args.out, document)


if __name__ == "__main__":
    main()
