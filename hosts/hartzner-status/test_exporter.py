"""Tests for exporter.py against a fixture of Beszel 0.21.2's PocketBase tables."""

import json
import os
import re
import sqlite3
import stat
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import exporter  # noqa: E402

ALLOW = [
    "homelab-n100-02",
    "homelab-um773-01",
    "homelab-n100-03",
    "homelab-n100-04",
    "homelab-n100-01",
]
KEYS = {"id", "online", "lastSeen", "uptimeSeconds", "cpuPercent", "memPercent", "cpu24h"}
NOW = datetime(2026, 12, 27, 15, 0, 30, tzinfo=timezone.utc)


def pb(ts: datetime) -> str:
    """PocketBase's stored date format."""
    return ts.strftime("%Y-%m-%d %H:%M:%S.") + f"{ts.microsecond // 1000:03d}Z"


def leaky_info(**kw):
    info = {
        "h": "secret-hostname",
        "k": "6.18.0",
        "m": "Intel N100",
        "os": 1,
        "efs": {"/srv/private": 12.0},
        "v": "0.21.2",
        "dp": 40.0,
        "la": [0.1, 0.2, 0.3],
    }
    info.update(kw)
    return json.dumps(info)


def make_db(path: Path, systems, stats=()):
    db = sqlite3.connect(path)
    db.execute("PRAGMA journal_mode=WAL")
    db.execute(
        "CREATE TABLE systems (id TEXT PRIMARY KEY, name TEXT, status TEXT, host TEXT,"
        " port TEXT, info JSON, users JSON, created TEXT, updated TEXT)"
    )
    db.execute(
        "CREATE TABLE system_stats (id TEXT PRIMARY KEY, system TEXT, stats JSON,"
        " type TEXT, created TEXT, updated TEXT)"
    )
    for sid, name, status, info, updated in systems:
        db.execute(
            "INSERT INTO systems VALUES (?, ?, ?, '100.64.0.1', '45876', ?, '[]', ?, ?)",
            (sid, name, status, info, pb(updated), pb(updated)),
        )
    for i, (sid, cpu, typ, created) in enumerate(stats):
        db.execute(
            "INSERT INTO system_stats VALUES (?, ?, ?, ?, ?, ?)",
            (f"st{i}", sid, json.dumps({"cpu": cpu, "mp": 1.0, "m": 16}), typ, pb(created), pb(created)),
        )
    db.commit()
    db.close()


class ExporterTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.db = self.dir / "data.db"
        seen = NOW - timedelta(seconds=50)
        make_db(
            self.db,
            systems=[
                ("s02", "homelab-n100-02", "up", leaky_info(u=3542400, cpu=7.14, mp=38.25), seen),
                ("s773", "homelab-um773-01", "up", leaky_info(u=100, cpu=1.0, mp=2.0), seen),
                ("s03", "homelab-n100-03", "down", leaky_info(u=999, cpu=55.0, mp=66.0), NOW - timedelta(hours=3)),
                ("s04", "homelab-n100-04", "up", "{not json", seen),
                # homelab-n100-01 is missing on purpose.
                ("shz", "hz-cloud-01", "up", leaky_info(u=1, cpu=1, mp=1), seen),
                ("s59", "homelab-5900x-01", "up", leaky_info(u=1, cpu=1, mp=1), seen),
            ],
            stats=[
                # Hour 13:00 (three 20m rollups): mean 4.0.
                ("s02", 3.0, "20m", datetime(2026, 12, 27, 13, 0, 5, tzinfo=timezone.utc)),
                ("s02", 4.0, "20m", datetime(2026, 12, 27, 13, 20, 5, tzinfo=timezone.utc)),
                ("s02", 5.0, "20m", datetime(2026, 12, 27, 13, 40, 5, tzinfo=timezone.utc)),
                # Hour 14:00: mean 6.25 -> 6.2.
                ("s02", 6.0, "20m", datetime(2026, 12, 27, 14, 0, 5, tzinfo=timezone.utc)),
                ("s02", 6.5, "20m", datetime(2026, 12, 27, 14, 20, 5, tzinfo=timezone.utc)),
                # Hour 11:00, stored out of order: must still come first.
                ("s02", 2.0, "20m", datetime(2026, 12, 27, 11, 40, 5, tzinfo=timezone.utc)),
                # Ignored: other type, older than 24 h, other hosts.
                ("s02", 99.0, "10m", datetime(2026, 12, 27, 14, 30, 5, tzinfo=timezone.utc)),
                ("s02", 99.0, "20m", NOW - timedelta(hours=25)),
                ("shz", 99.0, "20m", datetime(2026, 12, 27, 14, 0, 5, tzinfo=timezone.utc)),
            ],
        )
        self.status = exporter.build_status(str(self.db), ALLOW, NOW)
        self.by_id = {h["id"]: h for h in self.status["hosts"]}

    def tearDown(self):
        self.tmp.cleanup()

    def test_shape(self):
        self.assertEqual(self.status["version"], 1)
        self.assertEqual(self.status["lab"], "hartzner")
        self.assertEqual(self.status["generatedAt"], "2026-12-27T15:00:30Z")
        self.assertEqual([h["id"] for h in self.status["hosts"]], ALLOW)
        self.assertEqual(set(self.status), {"version", "lab", "generatedAt", "hosts"})

    def test_only_allowlisted_hosts(self):
        text = json.dumps(self.status)
        self.assertNotIn("hz-cloud-01", text)
        self.assertNotIn("homelab-5900x-01", text)

    def test_only_allowlisted_fields(self):
        for h in self.status["hosts"]:
            self.assertEqual(set(h), KEYS, h["id"])
        text = json.dumps(self.status)
        for leak in ("secret-hostname", "6.18.0", "Intel N100", "/srv/private", "100.64.0.1", "0.21.2"):
            self.assertNotIn(leak, text)

    def test_online_metrics(self):
        h = self.by_id["homelab-n100-02"]
        self.assertIs(h["online"], True)
        self.assertEqual(h["lastSeen"], "2026-12-27T14:59:40Z")
        self.assertEqual(h["uptimeSeconds"], 3542400)
        self.assertEqual(h["cpuPercent"], 7.1)
        self.assertEqual(h["memPercent"], 38.2)

    def test_offline_host_has_no_metrics(self):
        h = self.by_id["homelab-n100-03"]
        self.assertIs(h["online"], False)
        self.assertEqual(h["lastSeen"], "2026-12-27T12:00:30Z")
        self.assertIsNone(h["uptimeSeconds"])
        self.assertIsNone(h["cpuPercent"])
        self.assertIsNone(h["memPercent"])

    def test_missing_host_is_unknown(self):
        h = self.by_id["homelab-n100-01"]
        self.assertEqual(
            h,
            {"id": "homelab-n100-01", "online": None, "lastSeen": None, "uptimeSeconds": None,
             "cpuPercent": None, "memPercent": None, "cpu24h": []},
        )

    def test_cpu24h_hourly_oldest_first(self):
        self.assertEqual(self.by_id["homelab-n100-02"]["cpu24h"], [2.0, 4.0, 6.2])
        self.assertEqual(self.by_id["homelab-um773-01"]["cpu24h"], [])

    def test_bad_info_json_is_null(self):
        h = self.by_id["homelab-n100-04"]
        self.assertIs(h["online"], True)
        self.assertIsNone(h["cpuPercent"])
        self.assertIsNone(h["uptimeSeconds"])

    def test_paused_or_pending_is_unknown(self):
        db = self.dir / "p.db"
        make_db(db, systems=[("a", "homelab-n100-02", "paused", leaky_info(u=1, cpu=1, mp=1), NOW)])
        h = exporter.build_status(str(db), ALLOW, NOW)["hosts"][0]
        self.assertIsNone(h["online"])
        self.assertIsNone(h["cpuPercent"])

    def test_missing_db_raises_and_keeps_old_file(self):
        out = self.dir / "status.json"
        out.write_text("old")
        result = subprocess.run(
            [sys.executable, str(HERE / "exporter.py"), "--db", str(self.dir / "nope.db"),
             "--out", str(out), *(a for h in ALLOW for a in ("--host", h))],
            capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(out.read_text(), "old")
        self.assertFalse((self.dir / "nope.db").exists(), "must not create the database")

    def test_cli_writes_atomically_0644(self):
        out = self.dir / "public" / "status.json"
        out.parent.mkdir()
        subprocess.run(
            [sys.executable, str(HERE / "exporter.py"), "--db", str(self.db), "--out", str(out),
             *(a for h in ALLOW for a in ("--host", h))],
            check=True,
        )
        data = json.loads(out.read_text())
        self.assertEqual([h["id"] for h in data["hosts"]], ALLOW)
        self.assertRegex(data["generatedAt"], r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
        self.assertEqual(stat.S_IMODE(os.stat(out).st_mode), 0o644)
        self.assertEqual(sorted(p.name for p in out.parent.iterdir()), ["status.json"])


if __name__ == "__main__":
    unittest.main()
