<p align="center">
  <img src="app/aftertrace.svg" width="76" alt="">
</p>

<h1 align="center">Aftertrace</h1>

<p align="center"><strong>Rewind your KDE Plasma desktop to see what was running when it slowed down.</strong></p>

<p align="center">
  <a href="https://github.com/fluxism/aftertrace/releases/latest">Download</a> ·
  <a href="#install-a-release">Install</a> ·
  <a href="#investigate-a-slowdown">Screenshots</a> ·
  <a href="docs/setup.md">Optional features</a> ·
  <a href="docs/reference.md">Reference</a>
</p>

By the time you open a system monitor, the spike may be over. Aftertrace samples CPU, GPU, VRAM, system memory, disk I/O and running processes every four seconds. Drag the timeline back to the spike to see which processes were busy, even if they’ve since closed.

[![Aftertrace timeline at 14:26:04 showing a CPU spike, heavy disk activity and Blender at the top of the process list](docs/replay.png)](docs/replay.png)

*In this simulated recording, CPU usage reached 94% at 14:26:04. Blender was using nearly four CPU cores and writing 24.3 MiB/s. All screenshots use synthetic data.*

## Investigate a slowdown

| [![Incidents showing high CPU and I/O pressure alongside a KWin frame delay](docs/incidents.png)](docs/incidents.png) | [![Diagnose report showing the busiest processes and peak resource usage around the selected time](docs/diagnose.png)](docs/diagnose.png) |
| --- | --- |
| **Incidents** · Select **Review** to jump to a spike. Aftertrace saves up to two minutes of detail on either side. | **Diagnose** · Select **Analyze** to see the busiest processes, nearby events and peaks within a minute of the cursor. No AI model required. |

- **Follow a process.** Filter by name or PID, step through samples with **Alt + ← / →**, or open **Exited** for processes that ended in the preceding ten minutes. Press **Ctrl + L** to return to live data.
- **Check an update.** Compare resource use in the six hours before and after a pacman transaction or kernel change. A workload change can also explain a difference.
- **Look back after a reboot.** Review recording gaps and interruptions alongside available kernel messages from the previous boot.

## Install a release

Download the matching package from the [latest release](https://github.com/fluxism/aftertrace/releases/latest). Run `uname -m` to check your CPU. Choose **amd64** for `x86_64` or **arm64** for `aarch64`. The desktop integrations target KDE Plasma 6.

From the folder containing your download, run the command for your distribution. Download only one version and architecture into that folder.

| Distribution | Install |
| --- | --- |
| CachyOS, Arch Linux or Arch Linux ARM | `sudo pacman -U ./aftertrace-*.pkg.tar.zst` |
| Debian 13 | `sudo apt install ./aftertrace_*.deb` |
| Fedora 44 | `sudo dnf install ./aftertrace-*.rpm` |

Start the recorder as your normal user and open the viewer.

```sh
systemctl --user daemon-reload
systemctl --user enable --now aftertrace.service
aftertrace
```

The [binary tarball and checksum guide](docs/reference.md#release-packages) covers manual installs. If you previously installed from source under `~/.local`, your local launcher and service may still take precedence over the system package.

## Build from source on CachyOS

These steps build Aftertrace from source for your user account on **KDE Plasma 6** with **Python 3.14 or newer**. Open **Konsole** and run the commands as your normal user.

### 1. Install the dependencies

```sh
sudo pacman -S --needed base-devel git rust sqlite python pyside6 kirigami python-dbus python-gobject clang bpf libbpf linux-api-headers
```

### 2. Get the source

Skip the first command if you already have a checkout in `~/aftertrace`.

```sh
git clone https://github.com/fluxism/aftertrace.git ~/aftertrace
cd ~/aftertrace
```

**Just trying it out?** Run `./run` here and skip step 3. It builds the app and records while the window is open. The history stays on disk after you close it.

### 3. Install and start recording at login

```sh
make install PREFIX="$HOME/.local" SYSTEMD_DIR="$HOME/.local/share/systemd/user"
systemctl --user daemon-reload
systemctl --user enable --now aftertrace.service
~/.local/bin/aftertrace
```

Look for **Recording** in the sidebar. The first sample takes a few seconds. You can now close the window and reopen **Aftertrace** from the application menu whenever you need it.

Enable **Settings → Close to system tray** to hide the window when you close it. Click the tray icon to bring it back. Use **Exit** in the sidebar to quit the viewer. You can also right-click the Aftertrace tray icon for **Settings** or **Exit**. The background service keeps recording until you choose **Stop recorder** in Settings. When launched with `./run`, the viewer stops its own recorder on exit.

<details>
<summary>Check the recorder or turn off automatic recording</summary>

If the timeline stays empty, check the service in Konsole.

```sh
systemctl --user status aftertrace.service --no-pager
```

To stop recording now and disable it at login, run the following command. This leaves existing history on disk.

```sh
systemctl --user disable --now aftertrace.service
```

</details>

## Plasma shortcuts and optional features

| To do this | In Plasma |
| --- | --- |
| Jump back ten minutes | Open KRunner with **Alt + Space** and enter `trace 10m`. |
| Open the replay overlay | Enable **Aftertrace replay** in **System Settings → Window Management → KWin Scripts**, then press **Meta + Shift + F**. |
| Monitor the desktop from the panel | Right-click the panel, choose **Add Widgets** and search for **Aftertrace**. |

The [optional setup guide](docs/setup.md) covers eBPF for processes that start and finish between samples, KWin frame timing, and offline explanations with llama.cpp. GPU readings depend on driver support.

## What gets recorded?

Aftertrace stores process names, IDs, resource counters and event times in an **unencrypted local database** under `~/.local/state/aftertrace` by default. It does not capture command arguments, window titles, keystrokes or screen contents.

The recorder keeps one hour of process detail, one day of metrics and 30 days of minute summaries. It preserves the last 24 incident windows for up to seven days. Review process names before sharing reports or screenshots.

See the [technical reference](docs/reference.md) for recording limits, data storage, Arch packaging, CLI examples and tests.

## License

[GNU GPL v3.0 or later](LICENSE)
