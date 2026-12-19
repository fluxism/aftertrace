# Aftertrace

Aftertrace records CPU, GPU, memory, disk activity and running processes every four seconds. When your KDE desktop slows down, drag the timeline back to see what was happening.

**Already installed?** Open **Aftertrace** from the KDE application menu or run `aftertrace` in Konsole. If you see **Recording**, you're ready.

## Install on CachyOS with KDE Plasma

On an up-to-date CachyOS system with Python 3.14 or newer, open **Konsole** and run these steps as your normal user. This installs Aftertrace for your account and starts recording at login.

### 1. Install the dependencies

```sh
sudo pacman -S --needed base-devel git rust sqlite python pyside6 kirigami python-dbus python-gobject clang bpf libbpf linux-api-headers
```

If `sudo` asks for your password, type it **in Konsole** and press Enter. No characters appear as you type. If you used `sudo` recently, it may skip the prompt.

### 2. Build and install Aftertrace

If you already have `~/aftertrace`, skip the clone command. Otherwise, use a GitHub account with SSH access to this repository.

```sh
git clone git@github.com:fluxism/aftertrace.git ~/aftertrace
```

Run these two commands from your normal account. The first build can take a few minutes.

```sh
cd ~/aftertrace
make install PREFIX="$HOME/.local" SYSTEMD_DIR="$HOME/.local/share/systemd/user"
```

### 3. Start recording and open the app

```sh
systemctl --user daemon-reload
systemctl --user enable --now aftertrace.service
~/.local/bin/aftertrace
```

Wait a few seconds. You should see **Recording** and the first readings on the timeline. Closing the window leaves the recorder running.

## Find a slowdown

Drag across the chart or open **Incidents** and select **Review**. Sort the process list by CPU or memory. **Exited** shows programs that have already closed. Press **Ctrl+L** to return to live data.

![Aftertrace showing a simulated slowdown](docs/replay.png)

## Optional setup

- **Overlay** — Enable **Aftertrace replay** in **System Settings → Window Management → KWin Scripts**. Press **Meta+Shift+F** to open it.
- **Panel widget** — Right-click your panel, choose **Add Widgets**, and search for **Aftertrace**.
- **KRunner** — Press **Alt+Space** and type `trace 10m` to rewind ten minutes.
- **Local AI, eBPF and frame timing** — See the [optional setup guide](docs/setup.md). The timeline works without these extras.

## If the timeline stays empty

Run `systemctl --user status aftertrace.service --no-pager`. If the recorder is inactive, run `systemctl --user restart aftertrace.service`. If the unit is missing, repeat steps 2 and 3.

To stop recording and turn off automatic startup, run `systemctl --user disable --now aftertrace.service`.

[Data storage, privacy and technical details](docs/reference.md)
