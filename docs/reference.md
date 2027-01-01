# Aftertrace reference

[Back to installation](../README.md#install-a-release)

## Investigate a slowdown

1. Drag the chart cursor or press Alt+Left / Alt+Right to step four seconds. Replay advances eight seconds of history per second. Ctrl+L returns to the newest recording.
2. Click a column heading to sort. Filter by name or PID. Process CPU is measured in units of one core, so a multithreaded workload can exceed 100%. RSS is resident memory. Disk values are MiB/s. A dash denotes unavailable data. Process I/O is limited by procfs permissions. The disk chart scales to the visible peak. Wider time ranges draw per-bucket peaks while the table shows a single sample.
3. **Exited** lists up to 2,000 exits in the ten minutes ending at the selected time. Timestamps mark detection. PID and start ticks distinguish process lifetimes. Processes that start and end between polls require the optional exit sensor. Their RSS may be unknown.
4. **Incidents** includes pressure spikes, slow presentations, interruptions, gaps and kernel changes. Review opens the surrounding history. Previous boot reads matching suspend, hibernation, GPU, watchdog and memory messages on demand when the system journal allows it. Missing messages or a recording gap alone cannot prove a failed wake.
5. **Updates** reads the last 50 upgrade or downgrade transactions in the current pacman log, plus observed kernel transitions. It compares six-hour windows around a change with at least 150 samples on each side. Increases of 10 CPU, 8 RAM, 4 memory pressure or 10 I/O pressure percentage points are highlighted. A workload change may explain the difference.
6. **Diagnose** reports the selected sample, leading consumers, nearby events and peaks within one minute on each side. Ask “Why did the desktop stall 20 minutes ago?” to target a relative time. Questions without a relative interval use the selection.

## Local model

In Settings choose a trusted GGUF instruction model and a recent llama.cpp `llama-cli` with single-turn, offline and reasoning controls. Alternatively set `AFTERTRACE_MODEL` and `AFTERTRACE_LLAMA`. The app downloads nothing. A request passes the question and local evidence, including process names, to the selected executable via a temporary file. The process has a two-minute timeout. The measurements remain available if the model is absent or fails. Treat generated interpretations as hypotheses.

## Recording behavior and privacy

- Each four-second poll reads procfs and sysfs, including Linux pressure stall averages and the busiest available DRM `gpu_busy_percent` counter. GPU VRAM shows the highest percentage used among cards exposing both `mem_info_vram_used` and `mem_info_vram_total`. This can be a different card from the busiest GPU. Samples store the percentage and both byte counts. Minute summaries keep the peak percentage. Missing counters and samples recorded before VRAM tracking display a dash. CPU excludes I/O wait. Disk throughput aggregates whole devices with a hardware device link.
- Three consecutive readings at or above 92% CPU, 96% GPU, 10% memory pressure or 40% I/O pressure trigger an incident. Hysteresis and a five-minute per-signal cooldown suppress repeats. Recorder delays starting at 500 ms and KWin delays starting at 100 ms also create incidents. Large clock or sleep gaps reset counters.
- SQLite WAL transactions commit metrics, exits and Zstandard-compressed process snapshots together. The recorder flags an unclean previous session at the last committed sample. It cannot capture activity while the kernel or machine is stopped.
- Rolling retention covers one hour of process data, one day of metrics, and 30 days of minute summaries and kernel markers. The most recent 24 incidents preserve up to two minutes of detail on each side for seven days, where recorded. Pruning occurs during recording. SQLite can reuse freed pages without shrinking its file.
- Data lives under `$XDG_STATE_HOME/aftertrace` or `~/.local/state/aftertrace`. Override with `AFTERTRACE_DIR` for an isolated session. The database contains process names, IDs, resource counters and event times. It is local and unencrypted. No command arguments, window titles, keystrokes or screen contents are captured. Close the viewer and stop recording before moving or deleting this directory.
- The eBPF helper is opt-in with `aftertraced --ebpf`. It reads only process-leader exits for the invoking UID. It uses a raw sched_process_exit tracepoint and needs permission to load and attach a BPF tracing program. Only the root-owned helper needs CAP_BPF and CAP_PERFMON. Reapply its restricted permissions after package upgrades. Installation grants no privileges. If the kernel denies loading, an event records the fallback to polling. Keep the recorder unprivileged.

## Release packages

Each [GitHub release](https://github.com/fluxism/aftertrace/releases) includes Debian, RPM, Arch and binary tar packages for AMD64 and ARM64. Download the matching file and `SHA256SUMS` to an empty directory, then run `sha256sum --check --ignore-missing SHA256SUMS`. Check that your download is listed as `OK`.

The binary `aftertrace-*-linux-*.tar.gz` contains a `usr/` tree built for the system prefix `/usr`. It includes the recorder, viewer, eBPF helper, user service and Plasma integrations. It uses the host's libraries. The two GitHub-generated source archives contain source code only.

For a manual installation, first install the [runtime dependencies](../packaging/nfpm.yaml) for your system. Use a recent glibc-based distribution with KDE Plasma 6, Python 3.14 (or Python 3.13 with `zstandard`), PySide6, Kirigami, Python D-Bus and GObject bindings, SQLite, libbpf and systemd. Review the archive before copying files. Manual installs bypass your package manager and can overwrite an existing installation.

```sh
tar -tzf aftertrace-*-linux-*.tar.gz
sudo tar --no-same-owner -xzf aftertrace-*-linux-*.tar.gz -C /
systemctl --user daemon-reload
systemctl --user enable --now aftertrace.service
aftertrace
```

The eBPF helper receives no extra privileges during installation. Build the [optional KWin frame sensor](setup.md#measure-kwin-frame-delays) against your installed KWin version.

### Publishing a release

Publish a GitHub release with a version tag such as `v1.2.3`. The [release workflow](../.github/workflows/release.yml) builds from the tagged commit, tests both architectures and attaches all eight packages plus checksums. Saving a draft or pushing a tag alone does not trigger publication. A manual workflow run tests the version in `Cargo.toml` and saves build artifacts without changing any release.

## Arch package builds

The [PKGBUILD](../packaging/PKGBUILD) is an alternative to the per-user install. It fetches the source from GitHub over HTTPS, so Git needs access to the repository. Build in a separate directory to keep makepkg's working files out of the source tree.

```sh
mkdir -p ~/aftertrace-package
cp ~/aftertrace/packaging/PKGBUILD ~/aftertrace-package/
cd ~/aftertrace-package
makepkg -si
systemctl --user daemon-reload
systemctl --user enable --now aftertrace.service
aftertrace
```

## Commands and verification

Run the commands below from the repository root. For a user install, add `~/.local/bin` to your PATH or use the full executable paths.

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
python tests/demo.py
make frames
bash tests/kwin.sh
```

The demo regenerates all three README screenshots with synthetic data. The main checks include Rust and Python tests, forced writer interruption, retention, real sampling, simulated slow frames, QML rendering and D-Bus queries. The optional KWin test uses a temporary profile, virtual Wayland display and separate session bus. It needs the KWin build dependencies in the PKGBUILD, Qt tools, sqlite3 and plasmawindowed. The tests never enable plugins on the current desktop.
