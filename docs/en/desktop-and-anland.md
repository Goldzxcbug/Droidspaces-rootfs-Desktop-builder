[Documentation index](README.md) · [Project home](../../README_english.md)

# Desktop Startup and Wayland (Anland / Zygone)

## Desktop auto-start

When `desktop_autostart` is enabled, the RootFS installs `desktop-session.service`. It runs the session as UID 1000 and reads `/etc/droidspaces-desktop.conf` to select the desktop.

| Desktop and backend | Manual command |
| --- | --- |
| KDE + X11 (unavailable on Fedora 45 and Arch) | `DISPLAY=:5 startplasma-x11` |
| KDE + Anland Wayland / Zygone | `startplasma-wayland` |
| KDE Mobile + Anland Wayland / Zygone | `startplasmamobile` |
| GNOME + Anland Wayland / Zygone | `gnome-session --session=gnome` |
| Anland Next | `/usr/bin/anland-session` |
| Niri + Anland Wayland | `/usr/bin/niri-anland` |
| Niri + Zygone | `start-desktop-session` |
| Hyprland + Anland Wayland | `/usr/bin/hyprland-anland` |
| Hyprland + Zygone | `start-desktop-session` |
| Mango + Anland Wayland | `/usr/bin/mango-anland` |
| Mango + Zygone | `start-desktop-session` |
| Denial + Anland Wayland | `/usr/bin/denial-anland` |
| Denial + Zygone | `start-desktop-session` |

After an unexpected exit, systemd retries after 2 seconds. More than 5 failures within 60 seconds pauses retries. A normal exit does not restart the session.

### X11

X11 uses `DISPLAY=:5`; install and start Termux:X11 on Android. If auto-start is disabled, run this in the container:

```bash
startplasma-x11
```

### Anland Wayland host setup

Anland Wayland supports Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch. KDE on Fedora 45 and Arch is Wayland-only (Anland Wayland or Zygone Wayland). Under Anland Wayland, KDE uses patched KWin/Xwayland; GNOME uses patched Mutter and installs a full desktop with common applications. Niri, Hyprland, Mango, and Denial include a lightweight session, terminal, XDG portal, audio, and fonts for users to extend. Their ARM64 packages are published by [`droidspaces-package`](https://github.com/Goldzxcbug/droidspaces-package) and installed from the matching Release during RootFS creation.

Prepare the Android device:

1. Download the device-matching `virtual-drm-daemon.zip` from [Anland Releases](https://github.com/superturtlee/anland/releases), install it as documented by that project, and reboot.
2. Download and install `app-debug.apk` from the same Release.
3. Enable hardware access in the Droidspaces container settings.
4. Use privileged mode and enable `nocaps` and `noseccomp`.
5. Configure SELinux for the device: use permissive mode or allow the Anland display service to access the required socket.
6. Add this bind mount in the advanced options:

   ```text
   /data/local/tmp/display_daemon.sock -> /run/display.sock
   ```

Start the container and log in as the normal user. For KDE run `startplasma-wayland`; KDE Mobile uses `startplasmamobile`; GNOME uses `gnome-session --session=gnome`.

### Zygone host setup and usage

The `zygone-wayland` display backend runs stock Wayland desktops and compositors without Anland patched packages. For compositors not packaged in official distribution repositories, prebuilt stock ARM64 packages from [`droidspaces-package`](https://github.com/Goldzxcbug/droidspaces-package) are installed via `install-zygone-compositor`:

- `KDE`, `KDE mobile`, `GNOME`: Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch (from official distribution repositories).
- `Niri`: Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch. Fedora 43/44/45 and Arch install upstream `niri` + `xwayland-satellite` from official repositories; Debian 13 and Ubuntu 26 install prebuilt stock `niri` + `xwayland-satellite` via `install-zygone-compositor niri` from the `anland-niri-packages` Release.
- `Hyprland`: Debian 13, Ubuntu 26.04, Fedora 43/44/45, and Arch. Debian 13 uses [Debian Backports](https://packages.debian.org/trixie-backports/arm64/hyprland), Ubuntu 26.04 uses [Universe](https://packages.ubuntu.com/resolute/hyprland) (binding `Super+R` to Fuzzel by default), and Arch uses `extra`; Fedora 43/44/45 install prebuilt stock Hyprland via `install-zygone-compositor hyprland` from the `anland-hyprland-packages` Release. Only the Debian 13 Zygone Hyprland build enables `trixie-backports`.
- `Mango`: Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch. All 6 distributions install prebuilt stock `/usr/bin/mango` and `/etc/mango/config.conf` via `install-zygone-compositor mango` from the `anland-mango-packages` Release alongside distribution Xwayland.
- `Denial`: Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch. All 6 distributions install prebuilt packages and the `/usr/bin/denial-zygone` launcher (which runs `dbus-run-session deniald --backend winit --wayland` nested against host `/run/zygone/wayland-0`) via `install-zygone-compositor denial` from the `anland-denial-packages` Release alongside distribution Xwayland and `dbus-run-session` (only `Anland Next` is Anland-only).

1. **Host preparation**: Install the Zygone KernelSU/Magisk module (`v1.3.0+`) on Android, ensure `zygone daemon` is running, and verify host readiness with `zygone check`.
2. **Container bind mount**: Zygone RootFS archives ship a generated `container.config` with `enable_anland=0`, `enable_termux_x11=0`, `enable_pulseaudio=0`, and the required bind mount:

   ```text
   /data/local/zygone/guest:/run/zygone
   ```

   If configuring the container manually, add this bind mount and keep Termux:X11 and Anland disabled. On auto-start, `start-desktop-session` waits for `/run/zygone/wayland-0` and sources `/run/zygone/env`.
3. **Audio**: The image installs `/etc/pipewire/pipewire.conf.d/zygone.conf` so PipeWire routes output through `pipe-tunnel` to `/run/zygone/speaker`; PulseAudio is not needed.
4. **Returning to Android and re-entering**: Use the Zygone menu/gesture to return to Android while keeping the desktop session alive, then run `zygone show` on the host to re-enter the desktop.
5. **Scaling and orientation**: Adjust display scaling in the Zygone menu; do **not** rotate the screen inside KDE/GNOME display settings.
6. **GNOME runtime mode**: GNOME 49/50 (Ubuntu 26, Fedora 43/44/45, Arch) launches via a systemd user drop-in with `gnome-shell --devkit` and preloads the `mutter-devkit` touch shim (`/usr/local/lib/droidspaces/libmdk-touch-shim.so`) so touch, pointer, and keyboard remain active simultaneously; Debian 13 (GNOME 48) uses a drop-in with `gnome-shell --nested --wayland`.
7. **In-container Zygone control and backend switching**: Run `droidspaces-tui` (`[2]` opens Zygone controls on `zygone-wayland`; `[B]` switches display backends) or run `droidspaces-zygone` directly:

   ```bash
   droidspaces-zygone                  # Open interactive control, diagnostics, and maintenance menu
   droidspaces-zygone --status         # Check Zygone mount, PipeWire audio, env conflicts, and desktop health
   droidspaces-zygone --set rotate 90  # Rootless live rotation (also supports touchpad/mouse/scale/brightness/cutout)
   droidspaces-zygone --repair-config  # Repair container-side Zygone PipeWire/env/GNOME config
   droidspaces-zygone --switch-backend anland-wayland  # Switch to Anland Wayland
   droidspaces-zygone --switch-backend zygone-wayland  # Switch from Anland to Zygone Wayland
   ```

   After switching backends, follow the printed Android Droidspaces checklist to update Anland/Termux:X11/PulseAudio toggles and bind mounts, then restart the container.

### Fcitx5 input method

Enable `enable_srf` when building the RootFS to install Fcitx5. Chinese builds include Pinyin by default. In a text field, press `Ctrl+Space` to switch input methods. GTK3/4 and recent Qt6 apps prefer the native Wayland input protocol. XWayland apps use XIM or the GTK and Qt input modules with the same Fcitx5 instance. Native GTK and Qt apps on Anland Next use the Fcitx5 toolkit modules.

Chrome in Wayland images defaults to Wayland input. To check XWayland, quit any open Chrome windows, run `google-chrome --ozone-platform=x11`, and test Pinyin in the address bar. You can also launch GTK apps with `GDK_BACKEND=x11` and Qt apps with `QT_QPA_PLATFORM=xcb` to test their XWayland input.

### Install or update Anland desktop packages

The build fetches matching packages automatically. To install them separately in a running ARM64 RootFS, run inside the container:

```bash
sudo install-anland-kde
```

The GNOME installer runs on Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch Linux ARM:

```bash
sudo install-anland-gnome
```

See the [script guide](../../scripts/README_english.md#anland-kde-installer) for installer options, download sources, and verification.
