import sqlite3
import tempfile
import unittest
from pathlib import Path

from history import (
    compare,
    evidence,
    nearest,
    pacman,
    processes,
    resolve_time,
    timeline,
    zstd,
)


class HistoryTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.db.row_factory = sqlite3.Row
        self.db.executescript("""
        CREATE TABLE metrics(t INTEGER PRIMARY KEY,cpu,ram,used,gpu,rd,wr,mempsi,iopsi,lag);
        INSERT INTO metrics VALUES(100,94,55,500,NULL,10,20,0,2,0),(104,2,50,500,NULL,8,7,1,1,0);
        CREATE TABLE frames(t,ms);
        CREATE TABLE snapshots(t,data);
        CREATE TABLE events(t,kind,title);
        CREATE TABLE minutes(t,n,cpu,ram,io,mempsi,iopsi);
        """)

    def tearDown(self):
        self.db.close()

    def test_point(self):
        self.assertEqual(nearest(self.db, 103)["t"], 104)
        self.assertEqual(timeline(self.db, 200, 9000)[0]["cpu"], 94)
        self.assertIsNone(evidence(self.db, 500))
        self.assertIn("GPU unavailable", evidence(self.db, 100))
        self.db.execute(
            "INSERT INTO snapshots VALUES(100,?)", (zstd.compress(b'[{"pid":42}]'),)
        )
        self.assertEqual(processes(self.db, 100), [dict(pid=42)])

    def test_vram_history(self):
        self.assertIsNone(timeline(self.db, 200, 9000)[0]["vram"])
        self.assertIn("VRAM   unavailable", evidence(self.db, 100))
        self.db.executescript("""
        ALTER TABLE metrics ADD COLUMN vram REAL;
        ALTER TABLE metrics ADD COLUMN vram_used INTEGER;
        ALTER TABLE metrics ADD COLUMN vram_total INTEGER;
        PRAGMA user_version=2;
        UPDATE metrics SET vram=75,vram_used=3145728,vram_total=4194304 WHERE t=100;
        UPDATE metrics SET vram=0,vram_used=0,vram_total=4194304 WHERE t=104;
        """)
        self.assertEqual(timeline(self.db, 200, 9000)[0]["vram"], 75)
        self.assertEqual(nearest(self.db, 104)["vram"], 0)
        self.assertIn("75.0% (3 / 4 MiB)", evidence(self.db, 100))

    def test_relative(self):
        self.assertEqual(resolve_time("why 20 minutes ago?", 1, 5000), 3800)
        self.assertEqual(resolve_time("why now?", 2, 5000), 2)

    def test_regression(self):
        self.assertFalse(compare(self.db, 3600)[0])
        for t in range(0, 7200, 60):
            self.db.execute(
                "INSERT INTO minutes VALUES(?,15,?,60,0,0,0)",
                (t, 15 if t < 3600 else 300),
            )
        self.assertTrue(compare(self.db, 3600)[0])

    def test_package_grouping(self):
        with tempfile.TemporaryDirectory() as root:
            log = Path(root) / "pacman.log"
            log.write_text(
                "[2026-12-01T00:00:00-0500] [ALPM] upgraded mesa (1 -> 2)\n" * 2
            )
            self.assertEqual(len(pacman(log, 0)[0]["packages"]), 2)
