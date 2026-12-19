mod sample;
use anyhow::Result;
fn main() -> Result<()> {
    let mut sampler = sample::Sampler::new();
    sampler.sample()?;
    std::thread::sleep(std::time::Duration::from_secs(1));
    let f = sampler.sample()?;
    println!(
        "CPU {:.1}% RAM {:.1}% ({} MiB) GPU {:?}% read {:.1} write {:.1} MiB/s memory pressure {:?} I/O pressure {:?} processes {}",
        f.cpu,
        f.ram,
        f.used,
        f.gpu,
        f.read,
        f.write,
        f.mempsi,
        f.iopsi,
        f.procs.len()
    );
    Ok(())
}
