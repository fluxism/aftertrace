use anyhow::{Context, Result};
use serde::Serialize;
use std::{collections::HashMap, fs, path::PathBuf, time::Instant};

fn read(path: impl AsRef<std::path::Path>) -> String {
    fs::read_to_string(path).unwrap_or_default()
}
fn fields(s: &str, n: usize) -> Vec<u64> {
    s.split_whitespace()
        .skip(n)
        .map(|x| x.parse().unwrap_or_default())
        .collect()
}
fn cpu(s: &str) -> Option<(u64, u64)> {
    let a = fields(s.lines().next()?, 1);
    let total = a.get(..8)?.iter().sum::<u64>();
    Some((total, total - a[3] - a[4]))
}
fn memory(s: &str) -> Option<(f64, u64)> {
    let get = |key: &str| {
        s.lines()
            .find_map(|l| l.strip_prefix(key))?
            .split_whitespace()
            .next()?
            .parse::<u64>()
            .ok()
    };
    let total = get("MemTotal:")?;
    let used = total.checked_sub(get("MemAvailable:")?)?;
    if total == 0 {
        return None;
    }
    Some((100. * used as f64 / total as f64, used / 1024))
}
fn pressure(key: &str) -> Option<f64> {
    read(format!("/proc/pressure/{key}"))
        .lines()
        .next()?
        .split_whitespace()
        .nth(1)?
        .strip_prefix("avg10=")?
        .parse()
        .ok()
}
#[derive(Default)]
struct Proc {
    name: String,
    ticks: u64,
    rss: u64,
    io: Option<(u64, u64)>,
}
type Key = (u32, u64);
fn stat(pid: u32, s: &str, page: u64) -> Option<(Key, Proc)> {
    let (left, rest) = s.rsplit_once(") ")?;
    let name = left.split_once('(')?.1;
    let mut iter = rest.split_whitespace();
    let flags: u64 = iter.nth(6)?.parse().ok()?;
    if flags & 0x200000 != 0 {
        return None;
    } // PF_KTHREAD
    let user: u64 = iter.nth(4)?.parse().ok()?;
    let sys: u64 = iter.next()?.parse().ok()?;
    let start = iter.nth(6)?.parse().ok()?;
    let rss: u64 = iter.nth(1)?.parse().ok()?;
    Some((
        (pid, start),
        Proc {
            name: name.chars().filter(|c| !c.is_control()).collect(),
            ticks: user + sys,
            rss: rss * page / 1024,
            io: None,
        },
    ))
}
fn io(s: &str) -> Option<(u64, u64)> {
    let get = |k: &str| {
        s.lines()
            .find_map(|l| l.strip_prefix(k))?
            .trim()
            .parse()
            .ok()
    };
    Some((get("read_bytes:")?, get("write_bytes:")?))
}
#[derive(Serialize)]
pub struct Process {
    pub pid: u32,
    pub start: u64,
    pub name: String,
    pub cpu: f64,
    pub rss: u64,
    pub read: Option<f64>,
    pub write: Option<f64>,
    pub state: &'static str,
}
pub struct Vram {
    pub used: i64,
    pub total: i64,
}
impl Vram {
    fn parse(used: &str, total: &str) -> Option<Self> {
        let used = used.trim().parse().ok()?;
        let total = total.trim().parse().ok()?;
        (total > 0 && used >= 0 && used <= total).then_some(Self { used, total })
    }

    pub fn percent(&self) -> f64 {
        100. * self.used as f64 / self.total as f64
    }
}

pub struct Frame {
    pub frame_ms: Option<u32>,
    pub cpu: f64,
    pub ram: f64,
    pub used: u64,
    pub gpu: Option<u32>,
    pub vram: Option<Vram>,
    pub read: f64,
    pub write: f64,
    pub mempsi: Option<f64>,
    pub iopsi: Option<f64>,
    pub procs: Vec<Process>,
}
pub struct Sampler {
    hz: f64,
    page: u64,
    gpus: Vec<PathBuf>,
    last: Instant,
    cpu: (u64, u64),
    disks: HashMap<String, (u64, u64)>,
    procs: HashMap<Key, Proc>,
    warm: bool,
}
impl Sampler {
    pub fn new() -> Self {
        let gpus = fs::read_dir("/sys/class/drm")
            .into_iter()
            .flatten()
            .flatten()
            .filter(|e| {
                e.file_name()
                    .to_string_lossy()
                    .strip_prefix("card")
                    .is_some_and(|n| n.parse::<u32>().is_ok())
            })
            .map(|e| e.path().join("device"))
            .collect();
        Self {
            hz: unsafe { libc::sysconf(libc::_SC_CLK_TCK) } as f64,
            page: unsafe { libc::sysconf(libc::_SC_PAGESIZE) } as u64,
            gpus,
            last: Instant::now(),
            cpu: (0, 0),
            disks: HashMap::new(),
            procs: HashMap::new(),
            warm: false,
        }
    }
    pub fn sample(&mut self) -> Result<Frame> {
        let now = Instant::now();
        let secs = now.duration_since(self.last).as_secs_f64().max(0.001);
        let cpu_now = cpu(&read("/proc/stat")).context("CPU counters unavailable")?;
        let cpu = (100. * cpu_now.1.saturating_sub(self.cpu.1) as f64
            / cpu_now.0.saturating_sub(self.cpu.0).max(1) as f64)
            .min(100.);
        self.cpu = cpu_now;
        let (ram, used) = memory(&read("/proc/meminfo")).context("RAM counters unavailable")?;
        let gpu = self
            .gpus
            .iter()
            .filter_map(|p| read(p.join("gpu_busy_percent")).trim().parse::<u32>().ok())
            .filter(|n| *n <= 100)
            .max();
        let vram = self
            .gpus
            .iter()
            .filter_map(|device| {
                Vram::parse(
                    &read(device.join("mem_info_vram_used")),
                    &read(device.join("mem_info_vram_total")),
                )
            })
            .max_by(|a, b| a.percent().total_cmp(&b.percent()));
        let (mut rd, mut wr) = (0, 0);
        let mut disks = HashMap::new();
        for line in read("/proc/diskstats").lines() {
            let Some(name) = line.split_whitespace().nth(2) else {
                continue;
            };
            if !PathBuf::from("/sys/block")
                .join(name)
                .join("device")
                .exists()
            {
                continue;
            }
            let a = fields(line, 3);
            if a.len() < 7 {
                continue;
            }
            if let Some(&(r, w)) = self.disks.get(name) {
                rd += a[2].saturating_sub(r);
                wr += a[6].saturating_sub(w);
            }
            disks.insert(name.to_owned(), (a[2], a[6]));
        }
        self.disks = disks;
        let mut procs = Vec::new();
        let mut live = HashMap::new();
        let rate = |a: u64, b: u64| a.saturating_sub(b) as f64 / secs / 1048576.;
        for entry in fs::read_dir("/proc")?.flatten() {
            let Ok(pid) = entry.file_name().to_string_lossy().parse() else {
                continue;
            };
            let path = entry.path();
            let Ok(data) = fs::read(path.join("stat")) else {
                continue;
            };
            let Some((key, mut p)) = stat(pid, &String::from_utf8_lossy(&data), self.page) else {
                continue;
            };
            p.io = io(&read(path.join("io")));
            let old = self.procs.remove(&key);
            let delta = old
                .as_ref()
                .map(|o| p.ticks.saturating_sub(o.ticks))
                .unwrap_or_default();
            let pair = p.io.zip(old.as_ref().and_then(|o| o.io));
            procs.push(Process {
                pid,
                start: key.1,
                name: p.name.clone(),
                cpu: 100. * delta as f64 / self.hz / secs,
                rss: p.rss,
                read: pair.map(|(a, b)| rate(a.0, b.0)),
                write: pair.map(|(a, b)| rate(a.1, b.1)),
                state: if old.is_none() && self.warm {
                    "new"
                } else {
                    "running"
                },
            });
            live.insert(key, p);
        }
        for ((pid, start), p) in self.procs.drain() {
            procs.push(Process {
                pid,
                start,
                name: p.name,
                cpu: 0.,
                rss: p.rss,
                read: None,
                write: None,
                state: "exited",
            });
        }
        self.procs = live;
        self.warm = true;
        self.last = now;
        Ok(Frame {
            frame_ms: None,
            cpu,
            ram,
            used,
            gpu,
            vram,
            read: rd as f64 / 2048. / secs,
            write: wr as f64 / 2048. / secs,
            mempsi: pressure("memory"),
            iopsi: pressure("io"),
            procs,
        })
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn vram_counters() {
        assert_eq!(Vram::parse("1\n", "8\n").unwrap().percent(), 12.5);
        assert_eq!(Vram::parse("0", "8").unwrap().percent(), 0.);
        for (used, total) in [("", "8"), ("1", ""), ("0", "0"), ("9", "8")] {
            assert!(Vram::parse(used, total).is_none());
        }
    }
    #[test]
    fn counters() {
        assert_eq!(cpu("cpu  1 2 3 100 10 4 5 6 22 14"), Some((131, 21)));
        assert_eq!(
            memory("MemTotal: 4096 kB\nMemAvailable: 1024 kB"),
            Some((75., 3))
        );
        assert_eq!(
            io("read_bytes: 7\nwrite_bytes: 18\ncancelled_write_bytes: 6"),
            Some((7, 18))
        );
    }
    #[test]
    fn tricky_comm() {
        let (k, p) = stat(
            42,
            "42 (my) job) S 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21",
            4096,
        )
        .unwrap();
        assert_eq!(k, (42, 19));
        assert_eq!(p.name, "my) job");
        assert_eq!(p.ticks, 23);
        assert_eq!(p.rss, 84);
    }
}
