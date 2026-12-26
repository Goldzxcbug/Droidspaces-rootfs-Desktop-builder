[Documentation index](README.md) · [Project home](../../README_english.md)

# Advanced Usage

## Droidspaces TUI

The RootFS includes a maintenance menu for installing or updating Mesa, Hangover Wine, Wine fonts, Mission Center, and Anland / Zygone components and backend switching:

```bash
droidspaces-tui
# aliases: dstui or ds-tui
```

See the [script guide](../../scripts/README_english.md#droidspaces-tui) for download sources, integrity checks, cache management, updates, and uninstall behavior.

The main menu contains `[1] Mesa + VA-API`, `[2] Anland / Zygone`, `[3] Hangover Wine`, `[4] Wine fonts`, `[5] Mission Center`, and `[B] Switch display backend`. The Mesa page has a `[5] Video codecs` submenu for driver updates, removal, and live monitoring of codec, hardware status, processing size, and output FPS. Missing driver telemetry is reported as unknown. Press `q`, `Esc`, or `Ctrl+C` to exit the monitor and return to the menu.

## USB device management

All distributions include [Droidspaces USB Manager](https://github.com/Yizhou147/Droidspaces-USB-Manager). Enable hardware access for the container in Droidspaces, then launch it from the application menu or run this in KDE:

```bash
usb-manager
```

The `usb-passthrough` and `usb-storage-passthrough` commands are also available. See the [script guide](../../scripts/README_english.md#usb-manager-installer) for installation and updates.

## Install hardware firmware

Debian 13 and Ubuntu 24/25/26 images include `download-firmware`. Run it manually in the container when needed:

```bash
sudo download-firmware
```

It does not run during build or container startup. Dependencies and processing details are in the [script guide](../../scripts/README_english.md#firmware-tool).

## Local builds

Local builds require Docker, Docker Buildx, `xz`, and the TUI downloader tools: Bash, curl, GNU coreutils, and `flock` from util-linux. Cross-architecture builds also need a working QEMU/binfmt environment. The build entry points fetch and verify the current `Gold-bug-tui` release automatically.

TUI downloads use GitHub by default. Run `export DROIDSPACES_TUI_SOURCE=cnb` before building to use CNB. See the [script guide](../../scripts/README_english.md#tui-downloads-and-maintenance) for download and verification commands.

Native architecture example:

```bash
chmod +x build_rootfs-native.sh
./build_rootfs-native.sh \
  -i Debian-13.Dockerfile -v local -K KDE -L true \
  -B x11 -P socket -g true -a false -b true -c true \
  -d false -e true -f false -h false -n false \
  -S false -C true -u Gold
```

QEMU ARM64 example:

```bash
chmod +x build_rootfs-qemu-aarch64.sh
./build_rootfs-qemu-aarch64.sh \
  -i Ubuntu-26.Dockerfile -v local -K KDE -L true \
  -B anland-wayland -P none -g true -a false -b true -c true \
  -d false -e true -f false -h true -n true \
  -S false -C true -u Gold
```

The output name resembles `Ubuntu-26-kde-Wayland-Droidspaces-rootfs-aarch64-local.tar.xz`. The scripts use short command-line options; see the beginning of `build_rootfs-native.sh` or `build_rootfs-qemu-aarch64.sh` for the option mapping. `-C true/false` controls whether Google Chrome is installed (default `true`); pass `-C false` when you do not need Chrome, see [build options](build-options.md#skipping-google-chrome).

## Limitations

- Wayland (Anland / Zygone) is supported on Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch; KDE on Fedora 45 and Arch uses Wayland, while Ubuntu 24/25 use X11.
- GNOME is available on Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch Linux ARM with Anland Wayland and Zygone Wayland.
- KDE Mobile supports Anland Wayland and Zygone Wayland; only Anland Next is Anland Wayland-only.
- Niri, Hyprland, Mango, and Denial are available on Debian 13, Ubuntu 26, Fedora 43/44/45, and Arch Linux ARM with both Anland Wayland and Zygone Wayland (Denial runs nested via `--backend winit` under Zygone).
- Fedora may need hardware access on some devices. Debian/Ubuntu may lag when `noseccomp` is disabled or the host kernel lacks `USER_NS`.
- This project's QEMU/binfmt cross-architecture path is not currently recommended for Arch.

Anland and Zygone compositor prebuilt packages are maintained in the separate [`droidspaces-package`](https://github.com/Goldzxcbug/droidspaces-package) repository. See the [project home](../../README_english.md#acknowledgements) for acknowledgements.
