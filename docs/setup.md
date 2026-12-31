# Optional features on CachyOS

Start with the [basic installation](../README.md#install-a-release). Each feature below works independently. The eBPF and KWin build instructions assume a source checkout in `~/aftertrace` and the [build dependencies](../README.md#build-from-source-on-cachyos).

## Get local AI explanations

1. Open **Aftertrace → Settings → Offline diagnosis**.
2. Choose a trusted instruction model ending in `.gguf` and the `llama-cli` executable from llama.cpp. If both paths are already set, keep them.
3. Select a point on the timeline, open **Diagnose** and click **Analyze**.

**Local model** above the answer means inference ran. **Evidence only** means Aftertrace could not find the model or executable. Aftertrace does not download a model during installation.

## Catch short-lived processes with eBPF

The normal recorder can miss programs that start and finish between four-second samples. This optional helper records their exits.

Run these commands in **Konsole** from a trusted checkout. They install a separate copy of the recorder and helper under `/usr/local/lib/aftertrace`. Only the helper receives extra kernel permissions. Members of your primary group can run it. Each invocation monitors the caller's own processes.

```sh
cd ~/aftertrace
make
sudo install -d -o root -g root -m 755 /usr/local/lib/aftertrace
sudo install -o root -g root -m 755 target/release/aftertraced /usr/local/lib/aftertrace/
sudo install -o root -g "$(id -gn)" -m 750 target/release/aftertrace-exits /usr/local/lib/aftertrace/
sudo setcap cap_bpf,cap_perfmon=ep /usr/local/lib/aftertrace/aftertrace-exits
```

If asked, enter your password in the terminal. These commands use `sudo` directly. You do not need a KDE password dialog or a `finish-install` script.

Tell your recorder to use that copy and restart it.

```sh
mkdir -p ~/.config/systemd/user/aftertrace.service.d
printf '%s\n' '[Service]' 'ExecStart=' 'ExecStart=/usr/local/lib/aftertrace/aftertraced --ebpf' > ~/.config/systemd/user/aftertrace.service.d/90-ebpf.conf
systemctl --user daemon-reload
systemctl --user restart aftertrace.service
```

Wait five seconds and run `systemctl --user status aftertrace.service --no-pager`. Look for both `aftertraced --ebpf` and a running `aftertrace-exits` child. If you see `EPERM`, the kernel denied the helper and ordinary polling continues.

Repeat the copy and permission commands after rebuilding. To undo this override, delete only `90-ebpf.conf` and repeat the two `systemctl` commands.

## Measure KWin frame delays

This optional native plugin runs inside KWin. Build it against the version of KWin you use. Rebuild it after KWin upgrades.

```sh
cd ~/aftertrace
sudo pacman -S --needed cmake ninja extra-cmake-modules vulkan-headers
make install-frames PREFIX="$HOME/.local" PLUGIN_DIR="$HOME/.local/share/aftertrace/qt-plugins/kwin/plugins"
```

For Plasma Wayland, the following steps add the plugin folder to KWin's search path. If you already set a custom `QT_PLUGIN_PATH` for KWin, preserve that path alongside the new directory.

```sh
mkdir -p ~/.config/systemd/user/plasma-kwin_wayland.service.d
printf '%s\n' '[Service]' "Environment=QT_PLUGIN_PATH=$HOME/.local/share/aftertrace/qt-plugins" > ~/.config/systemd/user/plasma-kwin_wayland.service.d/aftertrace.conf
kwriteconfig6 --file kwinrc --group Plugins --key aftertraceframesEnabled --type bool true
systemctl --user daemon-reload
```

Save your work, log out of Plasma and log back in. To check the plugin, run `qdbus6 org.kde.KWin /Plugins org.kde.KWin.Plugins.LoadedPlugins` and look for `aftertraceframes`.
