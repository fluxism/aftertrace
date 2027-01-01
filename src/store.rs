use crate::sample::Frame;
use anyhow::{Result, ensure};
use rusqlite::{Connection, OptionalExtension, params};
use std::{path::Path, time::Duration};

pub struct Store(pub Connection);
impl Store {
    pub fn open(path: &Path) -> Result<Self> {
        let mut conn = Connection::open(path)?;
        conn.busy_timeout(Duration::from_secs(5))?;
        let version = conn.query_row("pragma user_version", [], |r| r.get::<_, u32>(0))?;
        ensure!(version <= 2, "Database requires newer Aftertrace");
        conn.execute_batch("PRAGMA journal_mode=WAL;
        PRAGMA synchronous=FULL;
        PRAGMA wal_autocheckpoint=512;
        PRAGMA journal_size_limit=4194304;
        CREATE TABLE IF NOT EXISTS metrics(
          t INTEGER PRIMARY KEY,cpu REAL,ram REAL,used INTEGER,gpu INTEGER,rd REAL,wr REAL,mempsi REAL,iopsi REAL,lag INTEGER);
        CREATE TABLE IF NOT EXISTS frames(t INTEGER PRIMARY KEY,ms INTEGER);
        CREATE TABLE IF NOT EXISTS snapshots(t INTEGER PRIMARY KEY,data BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS exits(t INTEGER,pid INTEGER,name TEXT,rss INTEGER);
        CREATE INDEX IF NOT EXISTS exits_time ON exits(t);
        CREATE TABLE IF NOT EXISTS events(t INTEGER,kind TEXT,title TEXT,PRIMARY KEY(t,kind,title));
        CREATE TABLE IF NOT EXISTS minutes(t INTEGER PRIMARY KEY,n INTEGER,cpu REAL,ram REAL,io REAL,mempsi REAL,iopsi REAL);
        CREATE TABLE IF NOT EXISTS state(k TEXT PRIMARY KEY,v TEXT);")?;
        if version < 2 {
            let tx = conn.transaction()?;
            tx.execute_batch(
                "ALTER TABLE metrics ADD COLUMN vram REAL;
                ALTER TABLE metrics ADD COLUMN vram_used INTEGER;
                ALTER TABLE metrics ADD COLUMN vram_total INTEGER;
                ALTER TABLE minutes ADD COLUMN vram_peak REAL;
                PRAGMA user_version=2;",
            )?;
            tx.commit()?;
        }
        Ok(Self(conn))
    }
    pub fn start(&mut self, t: i64, boot: &str, kernel: &str) -> Result<()> {
        let tx = self.0.transaction()?;
        let get = |k: &str| {
            tx.query_row("SELECT v FROM state WHERE k=?", [k], |r| {
                r.get::<_, String>(0)
            })
            .optional()
        };
        let previous = get("boot")?;
        if get("active")?.is_some() {
            let end = tx
                .query_row("SELECT max(t) FROM metrics", [], |r| {
                    r.get::<_, Option<i64>>(0)
                })?
                .unwrap_or(t);
            let note = if previous.as_deref() != Some(boot) {
                "Boot changed after interrupted recording"
            } else {
                "Recording interrupted before clean shutdown"
            };
            tx.execute(
                "INSERT OR IGNORE INTO events VALUES(?,'incident',?)",
                params![end, note],
            )?;
        }
        if previous.as_deref() != Some(boot) {
            tx.execute(
                "INSERT OR IGNORE INTO events VALUES(?,'kernel',?)",
                params![t, kernel],
            )?;
        }
        tx.execute(
            "INSERT OR REPLACE INTO state VALUES('boot',?),('active','1')",
            [boot],
        )?;
        tx.execute(
            "INSERT OR IGNORE INTO events VALUES(?,'session','Recording started')",
            [t],
        )?;
        tx.commit()?;
        Ok(())
    }
    pub fn save(
        &mut self,
        t: i64,
        f: &Frame,
        lag: i64,
        events: &[(&str, String)],
        prune: bool,
    ) -> Result<()> {
        let vram = f.vram.as_ref().map(|v| v.percent());
        let blob = zstd::bulk::compress(&serde_json::to_vec(&f.procs)?, 1)?;
        let tx = self.0.transaction()?;
        tx.execute(
            "INSERT OR REPLACE INTO metrics VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)",
            params![
                t,
                f.cpu,
                f.ram,
                f.used as i64,
                f.gpu,
                f.read,
                f.write,
                f.mempsi,
                f.iopsi,
                lag,
                vram,
                f.vram.as_ref().map(|v| v.used),
                f.vram.as_ref().map(|v| v.total)
            ],
        )?;
        tx.execute(
            "INSERT OR REPLACE INTO snapshots VALUES(?,?)",
            params![t, blob],
        )?;
        if let Some(ms) = f.frame_ms {
            tx.execute("INSERT OR REPLACE INTO frames VALUES(?,?)", params![t, ms])?;
        }
        for p in f.procs.iter().filter(|p| p.state == "exited") {
            tx.prepare_cached("INSERT INTO exits VALUES(?,?,?,?)")?
                .execute(params![t, p.pid, p.name, p.rss as i64])?;
        }
        for (kind, title) in events {
            tx.execute(
                "INSERT OR IGNORE INTO events VALUES(?,?,?)",
                params![t, kind, title],
            )?;
        }
        tx.execute(
            "INSERT INTO minutes VALUES(?,1,?,?,?,?,?,?) ON CONFLICT(t) DO UPDATE SET
          n=n+1,cpu=cpu+excluded.cpu,ram=ram+excluded.ram,io=io+excluded.io,
          mempsi=mempsi+excluded.mempsi,iopsi=iopsi+excluded.iopsi,
          vram_peak=CASE WHEN vram_peak IS NULL OR excluded.vram_peak > vram_peak
                         THEN excluded.vram_peak ELSE vram_peak END",
            params![
                t / 60 * 60,
                f.cpu,
                f.ram,
                f.read + f.write,
                f.mempsi,
                f.iopsi,
                vram
            ],
        )?;
        if prune {
            // Keep two minutes on either side of each of the last 24 incidents.
            tx.execute(
                "DELETE FROM events WHERE t<? AND kind!='kernel'",
                [t - 7 * 86400],
            )?;
            tx.execute("DELETE FROM events WHERE t<?", [t - 30 * 86400])?;
            tx.execute("DELETE FROM minutes WHERE t<?", [t - 30 * 86400])?;
            for (table, age) in [
                ("exits", 3600),
                ("snapshots", 3600),
                ("metrics", 86400),
                ("frames", 86400),
            ] {
                tx.execute(&format!("WITH pins AS MATERIALIZED (SELECT t FROM events WHERE kind='incident' ORDER BY t DESC LIMIT 24)
                DELETE FROM {table} WHERE t<? AND NOT EXISTS
                (SELECT 1 FROM pins WHERE {table}.t BETWEEN pins.t-120 AND pins.t+120)"),[t-age])?;
            }
        }
        tx.commit()?;
        Ok(())
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn retention_and_crash() -> Result<()> {
        let mut s = Store::open(Path::new(":memory:"))?;
        let f = Frame {
            frame_ms: None,
            cpu: 1.,
            ram: 2.,
            used: 1,
            gpu: None,
            vram: Some(crate::sample::Vram { used: 3, total: 8 }),
            read: 1.,
            write: 1.,
            mempsi: None,
            iopsi: None,
            procs: vec![],
        };
        s.start(1, "boot", "test")?;
        for t in [1, 400, 500, 590, 900] {
            s.save(
                t,
                &f,
                0,
                &if t == 500 {
                    vec![("incident", "pressure".into())]
                } else {
                    vec![]
                },
                false,
            )?;
        }
        assert_eq!(
            s.0.query_row(
                "SELECT vram,vram_used,vram_total FROM metrics WHERE t=500",
                [],
                |r| Ok((
                    r.get::<_, f64>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, i64>(2)?
                ))
            )?,
            (37.5, 3, 8)
        );
        assert_eq!(
            s.0.query_row("SELECT vram_peak FROM minutes WHERE t=480", [], |r| r
                .get::<_, f64>(0))?,
            37.5
        );
        s.start(1000, "next", "test2")?;
        s.save(100000, &f, 0, &[], true)?;
        assert_eq!(
            s.0.query_row("SELECT count(*) FROM snapshots", [], |r| r.get::<_, i64>(0))?,
            5
        );
        assert_eq!(
            s.0.query_row(
                "SELECT count(*) FROM events WHERE kind='incident'",
                [],
                |r| r.get::<_, i64>(0)
            )?,
            2
        );
        s.save(800000, &f, 0, &[], true)?;
        assert_eq!(
            s.0.query_row("SELECT count(*) FROM snapshots", [], |r| r.get::<_, i64>(0))?,
            1
        );
        Ok(())
    }
}
