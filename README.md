# Aftertrace

A desktop flight recorder for CachyOS and KDE Plasma 6. Drag back to a slowdown, inspect the processes that were alive, and replay the next few minutes. The Rust recorder works independently of the Qt Quick viewer.

![Aftertrace replay with synthetic CPU, GPU, RAM, disk and process readings](docs/replay.png)

*This screenshot uses a synthetic workload. Reproduce it with `python tests/demo.py` after building the recorder.*

## Try it from a checkout

On a Plasma workstation with Rust, Cargo, a C build toolchain, pkgconf, SQLite development files, Python 3.14+, PySide6 and Kirigami installed, run

```sh
./run
```

This builds the release recorder and launches the desktop. The first sample arrives after four seconds. Closing the window stops the recorder it started. Another recorder cannot take ownership of an open recording. The desktop keeps the local history after it closes. `./run --overlay` opens the compact translucent view.

## Install on CachyOS or Arch

For a locally built package, use `sudo pacman -U /path/to/aftertrace-git-….pkg.tar.zst`. To build from Git, copy the recipe outside the checkout so makepkg's source directory stays separate. Git must have access to the repository.

```sh
package_dir=$(mktemp -d)
cp packaging/PKGBUILD "$package_dir/"
(cd "$package_dir" && makepkg -si)
systemctl --user daemon-reload
systemctl --user enable --now aftertrace.service
aftertrace
```

The included PKGBUILD targets Plasma 6.8 and builds the optional KWin plugin against the installed headers. Rebuild after KWin upgrades. A local package does not require an AUR listing. To turn off background recording run `systemctl --user disable --now aftertrace.service`. Settings also provides start and stop controls for the current session. Check `journalctl --user -u aftertrace.service` if fresh data stops arriving.

For a user-only install without the native KWin plugin, run `make install PREFIX="$HOME/.local"`, then reload the user service manager as above. Ensure `~/.local/bin` is on PATH. The default build includes the optional eBPF helper and needs clang, bpf (bpftool), libbpf and linux-api-headers. A Plasma session restart can be needed to discover new desktop files.

### KDE integrations

- In System Settings → Window Management → KWin Scripts, enable **Aftertrace replay**. **Meta+Shift+F** opens the overlay. Esc closes it. The shortcut can be reassigned in System Settings.
- Add **Aftertrace** from Plasma's widget picker. The widget reads CPU, GPU, memory and I/O pressure over the session bus and opens the timeline or incidents page.
- Enter `trace`, `trace 10m`, `trace 1h`, `trace incidents`, `trace updates` or `trace diagnose` in KRunner. The D-Bus service activates on demand.
- The native frame sensor is disabled by default. On a compatible packaged installation, load it for the current session with `qdbus6 org.kde.KWin /Plugins org.kde.KWin.Plugins.LoadPlugin aftertraceframes`. Use `UnloadPlugin` to stop it. It measures time from an outstanding repaint request to the next presentation per output and sends the peak every two seconds over a nonblocking local socket. No repaint is requested. Coalesced requests share a start time. Idle outputs can produce no data.

## Investigate a slowdown

1. Drag the chart cursor or press Alt+Left / Alt+Right to step four seconds. Replay advances eight seconds of history per second. Ctrl+L returns to the newest recording.
2. Click a column heading to sort. Filter by name or PID. Process CPU is measured in units of one core, so a multithreaded workload can exceed 100%. RSS is resident memory. Disk values are MiB/s. A dash denotes unavailable data. Process I/O is limited by procfs permissions. The disk chart scales to the visible peak. Wider time ranges draw per-bucket peaks while the table shows a single sample.
3. **Exited** lists up to 2,000 exits in the ten minutes ending at the selected time. Timestamps mark detection. PID and start ticks distinguish process lifetimes. Processes that start and end between polls require the optional exit sensor. Their RSS may be unknown.
4. **Incidents** includes pressure spikes, slow presentations, interruptions, gaps and kernel changes. Review opens the surrounding history. Previous boot reads matching suspend, hibernation, GPU, watchdog and memory messages on demand when the system journal allows it. Missing messages or a recording gap alone cannot prove a failed wake.
5. **Updates** reads the last 50 upgrade or downgrade transactions in the current pacman log, plus observed kernel transitions. It compares six-hour windows around a change with at least 150 samples on each side. Increases of 10 CPU, 8 RAM, 4 memory pressure or 10 I/O pressure percentage points are highlighted. A workload change may explain the difference.
6. **Diagnose** reports the selected sample, leading consumers, nearby events and peaks within one minute on each side. Ask “Why did the desktop stall 20 minutes ago?” to target a relative time. Questions without a relative interval use the selection.

### Local model

In Settings choose a trusted GGUF instruction model and a recent llama.cpp `llama-cli` with single-turn, offline and reasoning controls. Alternatively set `AFTERTRACE_MODEL` and `AFTERTRACE_LLAMA`. The app downloads nothing. A request passes the question and local evidence, including process names, to the selected executable via a temporary file. The process has a two-minute timeout. The measurements remain available if the model is absent or fails. Treat generated interpretations as hypotheses.

### Recording behavior and privacy

- Each four-second poll reads procfs and sysfs, including Linux pressure stall averages and the busiest available DRM `gpu_busy_percent` counter. Missing GPU support displays a dash. CPU excludes I/O wait. Disk throughput aggregates whole devices with a hardware device link.
- Three consecutive readings at or above 92% CPU, 96% GPU, 10% memory pressure or 40% I/O pressure trigger an incident. Hysteresis and a five-minute per-signal cooldown suppress repeats. Recorder delays starting at 500 ms and KWin delays starting at 100 ms also create incidents. Large clock or sleep gaps reset counters.
- SQLite WAL transactions commit metrics, exits and Zstandard-compressed process snapshots together. The recorder flags an unclean previous session at the last committed sample. It cannot capture activity while the kernel or machine is stopped.
- Rolling retention covers one hour of process data, one day of metrics, and 30 days of minute summaries and kernel markers. The most recent 24 incidents preserve up to two minutes of detail on each side for seven days, where recorded. Pruning occurs during recording. SQLite can reuse freed pages without shrinking its file.
- Data lives under `$XDG_STATE_HOME/aftertrace` or `~/.local/state/aftertrace`. Override with `AFTERTRACE_DIR` for an isolated session. The database contains process names, IDs, resource counters and event times. It is local and unencrypted. No command arguments, window titles, keystrokes or screen contents are captured. Close the viewer and stop recording before moving or deleting this directory.
- The eBPF helper is opt-in with `aftertraced --ebpf`. It reads only process-leader exits for the invoking UID. It uses a raw sched_process_exit tracepoint and needs permission to load and attach a BPF tracing program. Only the root-owned helper needs CAP_BPF and CAP_PERFMON. Reapply its restricted permissions after package upgrades. Installation grants no privileges. If the kernel denies loading, an event records the fallback to polling. Keep the recorder unprivileged.

## Commands and verification

```sh
aftertrace --status
aftertrace --events
aftertrace --at "$(date -d '10 minutes ago' +%s)"
aftertrace --ask "What was busy 5 minutes ago?"
aftertraced --samples 15
```

Use the last command only with a free recording directory. The CLI status and events are JSON.

```sh
make check
make frames
bash tests/kwin.sh
```

The main checks include Rust and Python tests, forced writer interruption, retention, real sampling, simulated slow frames, QML rendering and D-Bus queries. The optional KWin test uses a temporary profile, virtual Wayland display and separate session bus. It needs the KWin build dependencies in the PKGBUILD, Qt tools, sqlite3 and plasmawindowed. The tests never enable plugins on the current desktop.
