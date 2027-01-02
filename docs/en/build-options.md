[Documentation index](README.md) · [Project home](../../README_english.md)

# Build Options

Choose the target, desktop, display backend, and optional features on the GitHub Actions `Run workflow` page. Desktop images are intended for ARM64 Droidspaces containers.

## Distribution and desktop support

| Target | Base image | Desktop profiles | Anland Wayland | Zygone |
| --- | --- | --- | --- | --- |
| `Debian-13` | Debian 13 (trixie) | `none`, `KDE`, `KDE mobile`, `GNOME`, `Anland Next`, `Niri`, `Hyprland`, `Mango`, `Denial` | Yes | Yes (KDE / KDE mobile / GNOME / Niri / Hyprland / Mango / Denial) |
| `Ubuntu-24` | Ubuntu 24.04 | `none`, `KDE` | No | No |
| `Ubuntu-25` | Ubuntu 25.10 | `none`, `KDE` | No | No |
| `Ubuntu-26` | Ubuntu 26.04 | `none`, `KDE`, `KDE mobile`, `GNOME`, `Anland Next`, `Niri`, `Hyprland`, `Mango`, `Denial` | Yes | Yes (KDE / KDE mobile / GNOME / Niri / Hyprland / Mango / Denial) |
| `Fedora-43` | Fedora 43 | `none`, `KDE`, `KDE mobile`, `GNOME`, `Anland Next`, `Niri`, `Hyprland`, `Mango`, `Denial` | Yes | Yes (KDE / KDE mobile / GNOME / Niri / Hyprland / Mango / Denial) |
| `Fedora-44` | Fedora 44 | `none`, `KDE`, `KDE mobile`, `GNOME`, `Anland Next`, `Niri`, `Hyprland`, `Mango`, `Denial` | Yes | Yes (KDE / KDE mobile / GNOME / Niri / Hyprland / Mango / Denial) |
| `Fedora-45` | Fedora 45 | `none`, `KDE`, `KDE mobile`, `GNOME`, `Anland Next`, `Niri`, `Hyprland`, `Mango`, `Denial` | Yes (KDE is Wayland-only) | Yes (KDE / KDE mobile / GNOME / Niri / Hyprland / Mango / Denial) |
| `Arch` | Arch Linux ARM | `none`, `KDE`, `KDE mobile`, `GNOME`, `Anland Next`, `Niri`, `Hyprland`, `Mango`, `Denial` | Yes (KDE is Wayland-only) | Yes (KDE / KDE mobile / GNOME / Niri / Hyprland / Mango / Denial) |

`all` checks every known distribution for compatibility with the selected desktop and backend. `all-wayland` excludes Fedora 43 and uses `display_backend` to select distributions separately for the primary desktop and each extra desktop. To build Fedora 43, select `Fedora-43` or `all`.

- `anland-wayland` builds each Wayland desktop on Debian 13, Ubuntu 26, Fedora 44/45, and Arch. Selecting `x11` with `all-wayland` also uses Anland.
- `zygone-wayland` builds KDE, KDE mobile, GNOME, Niri, Hyprland, Mango, and Denial on Debian 13, Ubuntu 26, Fedora 44/45, and Arch (only `Anland Next` is `anland-wayland`-only).

Batch builds skip unsupported combinations and fail if no compatible targets remain. Single-distribution builds reject unsupported combinations. An explicit Zygone selection never falls back to Anland. The weekly rolling release (`droidspaces-rootfs-all-wayland`) publishes both Anland Wayland (8 desktops) and Zygone Wayland (7 desktops).

| Desktop | Description |
| --- | --- |
| `none` | Command-line environment; does not support `zygone-wayland`. |
| `KDE` | KDE Plasma; Fedora 45 and Arch support Wayland only (`anland-wayland` or `zygone-wayland`), Debian 13, Ubuntu 26, and Fedora 43/44 support X11, Anland Wayland, and Zygone, and Ubuntu 24/25 support X11 only. |
| `KDE mobile` | Touch-first Plasma Mobile; supports `anland-wayland` and `zygone-wayland` (`x11` auto-upgrades to `anland-wayland`). |
| `GNOME` | A full Wayland desktop on Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch Linux ARM supporting `anland-wayland` and `zygone-wayland` (no X11). Includes a terminal, file manager, settings, keyring, portal, and common document/media apps. |
| `Anland Next` | An Anland session with rootless Xwayland and mini-wm, without a full desktop; Wayland only. |
| `Niri`, `Hyprland`, `Mango`, `Denial` | Wayland compositors on Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch Linux ARM, providing a basic terminal, XDG portal, audio, and fonts without a full desktop application set. All four support both `anland-wayland` and `zygone-wayland` on all 6 distributions (`Denial` runs nested via `--backend winit` under Zygone). See [Desktop Startup and Wayland (Anland / Zygone)](desktop-and-anland.md). |

## Workflow inputs

| Input | Values / default | Description |
| --- | --- | --- |
| `build_target` | Distribution, `all`, `all-wayland`; default `Debian-13` | Select one distribution or build a batch filtered by desktop and backend. |
| `custom_username` | 1–32 letters, digits, `_`, or `-`, starting with a letter or `_`; default `Gold` | Normal RootFS user. |
| `desktop` | `none`, `KDE`, `KDE mobile`, `GNOME`, `Anland Next`, `Niri`, `Hyprland`, `Mango`, `Denial`; default `KDE` | Selects the primary desktop, i.e. the one that autostarts; `none` is command-line only. |
| `extra_desktops` | Comma-separated desktop names, e.g. `Niri,Hyprland`; empty by default | Build additional desktops alongside the primary desktop. Targets are filtered separately for each desktop. `none` cannot be combined with other desktops. |
| `desktop_autostart` | `true` / `false`; default `true` | Installs the desktop startup service; automatically disabled with a log notice when `desktop` is `none`. |
| `display_backend` | `x11` / `anland-wayland` / `zygone-wayland` | Defaults to `anland-wayland` in the Chinese workflow and `x11` in the English workflow; `x11` auto-upgrades to `anland-wayland` on Wayland-only targets/desktops; `zygone-wayland` supports `KDE`, `KDE mobile`, `GNOME`, `Niri`, `Hyprland`, `Mango`, and `Denial` on `Debian-13`, `Ubuntu-26`, `Fedora-43/44/45`, and `Arch`. |
| `PulseAudio` | `socket` / `tcp` / `none`; default `socket` | X11 audio forwarding; both `anland-wayland` and `zygone-wayland` force this to `none`. |
| `enable_zh_tz` | `true` / `false` | Installs Chinese locale and Shanghai timezone; defaults differ by workflow. |
| `gpu_driver` | `all` / `Qualcomm GPU` / `Mali GPU (Dual Drivers)` / `none`; default `all` | Unified GPU driver selector. On Debian 13 / Ubuntu 24.04 / Ubuntu 26.04 / Arch / Fedora 43–45 universal desktop images (Anland Wayland / Zygone Wayland / X11), official distro Mesa is preserved and drivers are installed under `/opt/droidspaces/gpu/` according to the selection: `all` installs Adreno + Mali `mali-lfdevs` + `mali-alhkxsj`; `Qualcomm GPU` installs Adreno only; `Mali GPU (Dual Drivers)` installs both Mali drivers only; `none` disables GPU driver pre-installation. Ubuntu 25 and CLI-only (`none`) images support Qualcomm Adreno only. For local builds, pass `-G <all|adreno|mali|none>`. |
| `nosnap` | `true` / `false` | Ubuntu only: removes Snap and prevents APT from reinstalling it; defaults differ by workflow. |
| `enable_systemd257` | `true` / `false`; default `false` | Tries the systemd 257 package family for old Android kernels; only `none` and standard `KDE` are supported. |
| `enable_chrome` | `true` / `false`; default `true` | Installs and configures native ARM64 Google Chrome in desktop images (`anland-wayland` and `zygone-wayland` share the Wayland hardware-acceleration wrapper and `droidspaces-gbm`); set it to `false` to build a RootFS without Chrome. |
| `enable_srf` | `true` / `false` | Installs Fcitx5; enabled by default in the Chinese workflow, disabled in English. |
| `enable_binfmt` | `true` / `false`; default `false` | Adds binfmt cross-architecture support; not recommended for Arch. |
| `enable_yj` | `true` / `false`; default `true` | Improves NAT and Android/Droidspaces hardware recognition. |
| `enable_kfgj` | `true` / `false`; default `false` | Installs development tools such as compilers, CMake, and Python. |
| `enable_zip` | `true` / `false`; default `true` | Installs common compression tools. |
| `enable_docker` | `true` / `false`; default `false` | Installs Docker packages in the RootFS. |
| `wayland_package_repository` | Public `owner/repository`; default `Goldzxcbug/droidspaces-package` | Selects the source for prebuilt Wayland (Anland and Zygone compositor) package Releases. |

For exact defaults, see `.github/workflows/build-rootfs-releases-en.yml` and `build-rootfs-releases.yml`. `enable_systemd257` is experimental and adds build time. Systems already at systemd 257 or older skip installation; details are in the [script guide](../../scripts/README_english.md).

## Skipping Google Chrome

Desktop images install Google Chrome by default (`none` command-line images never install it). Chrome comes from the `google-chrome-stable` package of Google's official repository, and the build also writes a launcher wrapper and desktop entries, so uninstalling the package alone leaves files behind under `/usr/local` and in the home directory. If you do not need Chrome, turn `enable_chrome` off and the image will contain no Chrome files at all:

- GitHub Actions: set `enable_chrome` to `false` in `Run workflow`.
- Local builds: pass `-C false` to `build_rootfs-native.sh` or `build_rootfs-qemu-aarch64.sh`.

### Removing Chrome from an existing RootFS

An imported RootFS can also be cleaned up by hand. Remove the package for your distribution first, then delete the private files written by the build:

```bash
# Debian / Ubuntu
sudo apt-get purge -y google-chrome-stable
sudo rm -f /etc/apt/sources.list.d/google-chrome.list /etc/apt/keyrings/google-chrome.asc

# Fedora
sudo dnf remove -y google-chrome-stable
sudo rm -f /etc/yum.repos.d/google-chrome.repo /etc/pki/rpm-gpg/RPM-GPG-KEY-google-chrome

# Arch Linux ARM
sudo pacman -Rns --noconfirm google-chrome
```

```bash
# Files written by the build: launcher, Wayland compatibility library (Anland / Zygone),
# desktop entries, and user data
sudo rm -f /usr/local/bin/google-chrome /usr/local/bin/google-chrome-stable
sudo rm -rf /usr/local/lib/droidspaces-gbm /usr/local/share/licenses/droidspaces-chrome-gbm
sudo rm -f /usr/local/share/applications/google-chrome.desktop \
           /usr/local/share/applications/com.google.Chrome.desktop
sudo rm -rf /opt/google/chrome
rm -f ~/.local/share/applications/google-chrome.desktop \
      ~/.local/share/applications/com.google.Chrome.desktop
rm -rf ~/.config/google-chrome ~/.cache/google-chrome
sudo apt-get autoremove -y   # or: sudo dnf autoremove -y
```

Log out and back in to the desktop session and the Chrome menu entry disappears. To avoid these files permanently, rebuild the RootFS with `enable_chrome=false`; the image is smaller and needs no manual cleanup.

## Generated Droidspaces recommendations

Native and QEMU builds generate `container.config` from the effective build options and include it in the RootFS archive. Droidspaces versions with recommendation support prefill their installation wizard from this file.

| Build option | Recommended setting |
| --- | --- |
| `anland-wayland` | `enable_anland=1`; Termux:X11 and PulseAudio off |
| `zygone-wayland` | `enable_anland=0`, `enable_termux_x11=0`, `enable_pulseaudio=0`, `bind_mounts=/data/local/zygone/guest:/run/zygone` |
| `x11` | `enable_termux_x11=1`; Anland off |
| X11 with `socket` audio | `enable_pulseaudio=1`; other audio choices use `0` |
| KDE or KDE Mobile | `allow_userns=1` |
| Docker enabled | `net_mode=nat`; otherwise keep the app default |
| GPU support enabled | `enable_gpu_mode=1` |
| Anland Next | `bind_mounts=/data/local/tmp/awl:/run/anland` |
| `enable_zh_tz=true` (Chinese locale and Shanghai timezone) | `dns_servers=114.114.114.114` |

Mount paths are set through `bind_mounts`; environment variables cannot be set through this file. When the host kernel does not support user namespaces, the corresponding KDE option remains checked but disabled and unavailable.
