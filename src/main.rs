mod frames;
mod sample;
mod store;
use anyhow::{Context, Result, ensure};
use sample::Frame;
use std::{
    env, fs,
    io::BufRead,
    path::PathBuf,
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
static QUIT: AtomicBool = AtomicBool::new(false);
extern "C" fn stop(_: i32) {
    QUIT.store(true, Ordering::Relaxed);
}
fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as i64
}
fn dir() -> Result<PathBuf> {
    if let Some(p) = env::var_os("AFTERTRACE_DIR") {
        return Ok(p.into());
    }
    Ok(env::var_os("XDG_STATE_HOME")
        .filter(|p| !p.is_empty())
        .map(PathBuf::from)
        .unwrap_or(PathBuf::from(env::var_os("HOME").context("Missing HOME")?).join(".local/state"))
        .join("aftertrace"))
}
#[derive(Default)]
struct Detector {
    counts: [u8; 4],
    last: [i64; 4],
}
impl Detector {
    fn check(&mut self, f: &Frame, t: i64) -> Option<String> {
        let mut reasons = vec![];
        for (i, (name, x, threshold)) in [
            ("CPU", f.cpu, 92.),
            ("GPU", f.gpu.unwrap_or_default() as f64, 96.),
            ("Memory pressure", f.mempsi.unwrap_or_default(), 10.),
            ("I/O pressure", f.iopsi.unwrap_or_default(), 40.),
        ]
        .into_iter()
        .enumerate()
        {
            if x >= threshold {
                self.counts[i] = self.counts[i].saturating_add(1);
                if self.counts[i] == 3 && (self.last[i] == 0 || t - self.last[i] >= 300) {
                    reasons.push(format!("{name} at {x:.0}%"));
                    self.last[i] = t;
                }
            } else if x < threshold * 0.9 || self.counts[i] < 3 {
                self.counts[i] = 0;
            }
        }
        (!reasons.is_empty()).then(|| reasons.join(" · "))
    }
}
fn main() -> Result<()> {
    let mut limit = None;
    let mut ebpf = false;
    let mut parent = None;
    let mut args = env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--samples" => {
                limit = Some(
                    args.next()
                        .context("Expected sample count")?
                        .parse::<u64>()?,
                )
            }
            "--ebpf" => ebpf = true,
            "--parent" => {
                parent = Some(args.next().context("Expected parent PID")?.parse::<i32>()?)
            }
            "--help" => {
                println!(
                    "aftertraced [--samples N] [--ebpf] [--parent PID]\nRecords every four seconds. AFTERTRACE_DIR overrides the state directory."
                );
                return Ok(());
            }
            _ => anyhow::bail!("Unknown option {arg}"),
        }
    }
    unsafe {
        libc::umask(0o077);
        for sig in [libc::SIGTERM, libc::SIGINT] {
            libc::signal(sig, stop as *const () as libc::sighandler_t);
        }
    }
    let dir = dir()?;
    fs::create_dir_all(&dir)?;
    let lock = fs::File::create(dir.join("writer.lock"))?;
    ensure!(
        unsafe {
            libc::flock(
                std::os::fd::AsRawFd::as_raw_fd(&lock),
                libc::LOCK_EX | libc::LOCK_NB,
            )
        } == 0,
        "Another recorder owns this directory"
    );
    let mut db = store::Store::open(&dir.join("history.sqlite"))?;
    let boot = fs::read_to_string("/proc/sys/kernel/random/boot_id")?;
    let kernel = fs::read_to_string("/proc/sys/kernel/osrelease")?;
    db.start(now(), boot.trim(), kernel.trim())?;
    let (sender, exits) = mpsc::sync_channel(2048);
    let mut helper = None;
    if ebpf {
        let mut child = Command::new(env::current_exe()?.with_file_name("aftertrace-exits"))
            .stdout(Stdio::piped())
            .spawn()?;
        let stdout = child.stdout.take().unwrap();
        thread::spawn(move || {
            for line in std::io::BufReader::new(stdout)
                .lines()
                .map_while(Result::ok)
            {
                if sender.send(line).is_err() {
                    break;
                }
            }
        });
        helper = Some(child);
    }
    let frames = frames::Frames::open();
    let mut last_slow = 0;
    let mut sampler = sample::Sampler::new();
    sampler.sample()?;
    let mut detector = Detector::default();
    let mut previous = now();
    let mut deadline = Instant::now() + Duration::from_secs(4);
    let mut n = 0;
    while !QUIT.load(Ordering::Relaxed) && limit != Some(n) {
        thread::sleep(deadline.saturating_duration_since(Instant::now()));
        if QUIT.load(Ordering::Relaxed)
            || parent.is_some_and(|pid| unsafe { libc::getppid() } != pid)
        {
            break;
        }
        let t = now();
        let lag = Instant::now()
            .saturating_duration_since(deadline)
            .as_millis() as i64;
        deadline = Instant::now() + Duration::from_secs(4);
        let mut events = vec![];
        let gap = t - previous;
        if !(0..=10).contains(&gap) {
            events.push(("gap", format!("Clock, sleep or recording gap ({gap} s)")));
            detector = Detector::default();
            sampler = sample::Sampler::new();
            sampler.sample()?;
            previous = t;
            db.0.execute(
                "INSERT OR IGNORE INTO events VALUES(?,'gap',?)",
                rusqlite::params![t, events[0].1],
            )?;
            continue;
        }
        previous = t;
        if lag >= 500 {
            events.push(("incident", format!("Recorder delayed by {lag} ms")));
        }
        let mut f = sampler.sample()?;
        f.frame_ms = frames.as_ref().and_then(|s| s.peak());
        if let Some(ms) = f.frame_ms
            && ms >= 100
            && t - last_slow >= 120
        {
            events.push(("incident", format!("KWin presentation delay · {ms} ms")));
            last_slow = t;
        }
        if let Some(note) = detector.check(&f, t) {
            events.push(("incident", note));
        }
        if let Some(child) = helper.as_mut()
            && child.try_wait()?.is_some()
        {
            events.push(("sensor", "eBPF unavailable · using procfs".into()));
            helper = None;
        }
        for line in exits.try_iter().take(2048) {
            let Some((pid, name)) = line.split_once(' ') else {
                continue;
            };
            let Ok(pid) = pid.parse::<u32>() else {
                continue;
            };
            if !f.procs.iter().any(|p| p.pid == pid && p.state == "exited") {
                f.procs.push(sample::Process {
                    pid,
                    start: 0,
                    name: name.into(),
                    cpu: 0.,
                    rss: 0,
                    read: None,
                    write: None,
                    state: "exited",
                });
            }
        }
        db.save(t, &f, lag, &events, n % 20 == 0)?;
        n += 1;
    }
    if let Some(mut child) = helper {
        let _ = child.kill();
        let _ = child.wait();
    }
    db.0.execute("DELETE FROM state WHERE k='active'", [])?;
    Ok(())
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn pressure_is_debounced() {
        let mut d = Detector::default();
        let mut f = Frame {
            frame_ms: None,
            cpu: 99.,
            ram: 80.,
            used: 1,
            gpu: None,
            vram: None,
            read: 0.,
            write: 0.,
            mempsi: None,
            iopsi: None,
            procs: vec![],
        };
        let triggers: Vec<_> = (1..500).filter(|t| d.check(&f, *t).is_some()).collect();
        assert_eq!(triggers, vec![3]);
        f.cpu = 1.;
        d.check(&f, 500);
        f.cpu = 100.;
        assert_eq!((501..505).filter(|t| d.check(&f, *t).is_some()).count(), 1);
    }
}
