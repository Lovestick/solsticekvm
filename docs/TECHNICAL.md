# Technical details

The plain-language overview is in the [README](../README.md). This page holds the
hardware notes, configuration, project layout and credits.

## Hardware

- **Video in:** front HDMI input (Toshiba TC358840 -> Qualcomm CAMSS), 1080p60 + stereo audio on mainline Linux 6.12.
- **Keyboard/mouse out:** front USB-C port as a USB HID gadget (configfs `f_hid`). The USB controller has only 3 IN endpoints, used by keyboard, absolute mouse and virtual media.
- **Network + power:** single PoE+ cable.
- **HDMI outputs** stay free for a local dashboard or, later, a retro-gaming mode.
- **Software:** [PiKVM's kvmd](https://github.com/pikvm/kvmd) on Debian 12, in a Python 3.14 venv at `/opt/kvmd`, with pod-specific setup and extras. The old SolsticeKVM page is an automatic fallback.
- **Video:** MJPEG at 15 fps by default (µStreamer with a patch that skips unchanged frames). Hardware H.264 is parked ([issue 10](https://github.com/Lovestick/solsticekvm/issues/10)).
- **Health:** systemd hardware watchdog (qcom_wdt, 30 s), reboot 10 s after a kernel panic, persistent journal, and a capture check that rebuilds the HDMI pipeline if the stream loses a live signal.

## Configuration

PiKVM has no settings page for its configuration. The web UI changes only per-session
things (stream quality and fps, keyboard and mouse options) and runs actions (GPIO
buttons, virtual media uploads). Everything else is YAML, edited over SSH:

| What | Where | Apply with |
| --- | --- | --- |
| kvmd settings (stream, HID, GPIO, OCR, VNC...) | `/etc/kvmd/override.yaml` or a file in `/etc/kvmd/override.d/`. Never edit `main.yaml`, which the installer owns | `sudo systemctl restart kvmd kvmd-nginx` |
| kvmd users and passwords | `sudo kvmd-htpasswd list / set / del` ([LOGIN.md](LOGIN.md)) | immediate |
| Your site's target, Wake-on-LAN and alert settings | `/etc/solsticekvm/solsticekvm.conf` (template: [install/solsticekvm.conf.example](../install/solsticekvm.conf.example)) | `kvmd-extras.sh wol`, `systemctl restart solsticekvm-watch` |
| Fallback page access code | `/etc/solsticekvm/token` | `systemctl restart solsticekvm-web` |

Check a kvmd change before restarting with `sudo /opt/kvmd/venv/bin/kvmd -m`, which prints
the merged config or the error.

## Status

| Piece | State |
| --- | --- |
| Fastboot access, factory backup | Done ([docs/backup.md](backup.md)) |
| Linux 6.12.22 KVM kernel (HDMI-in, USB gadget, boot-freeze fixes) | Done, flashed as default boot |
| kvmd web UI, virtual media, fallback page | Done |
| Watchdog, persistent logs, capture health | Done |
| Wake-on-LAN, VNC, OCR, crash alerts | Done |
| Hardware H.264 (Venus) | Parked ([issue 10](https://github.com/Lovestick/solsticekvm/issues/10)) |
| Retro-gaming / dashboard mode on HDMI out | Later |

What's next: [ROADMAP.md](ROADMAP.md).

## Layout

| Folder | What |
| --- | --- |
| `setup.sh` | One-command install, update (with rollback) and status |
| `kernel/` | Patch order, KVM config fragment, device-tree fixes, Docker-based cross build |
| `install/` | SolsticeKVM base: bundle, installer, units, site-config template |
| `capture/`, `gadget/`, `web/` | HDMI-in setup, legacy USB gadget, fallback page and HID helper |
| `kvmd/` | kvmd installer, pod config, units, ustreamer patch, extras |
| `health/` | Watchdog, journal, panic reboot, capture health check |
| `watch/` | Crash watcher (screen OCR, netconsole, ntfy) |
| `docs/` | Backup procedure, kvmd spike notes, roadmap |

## Safety

- Never flash an unsigned boot image; always `fastboot boot` (RAM-boot) a new image first.
- Never overwrite `persist`, `modem`, `bluetooth`/`bt_firmware`, `modemst1/2`, `fsg`, `aboot`.
- Run with the heatsink seated. Without it the SoC hit 82 °C within seconds under load.
- Default Debian login on the community images is `pod`/`pod`: change it before exposing a KVM.
- Never tear down the USB gadget while the pod runs (removing gadget functions live hung its kernel). Switching between kvmd and the fallback always takes a reboot.
- Keep site details (IPs, MACs, tokens, ntfy topics) in `/etc` on the pod, never in a fork of this repository.

No vendor blobs, firmware, or partition images are stored in this repository.

## Acknowledgements

This project stands on other people's work. None of their code is copied into this
repository; the kernel build fetches upstream sources at build time, and the KVM software
is installed from its own packages.

| Project | Used for | License |
| --- | --- | --- |
| [Linux](https://kernel.org/) 6.12 | Kernel; the `.dtsi` files here are kernel device-tree fragments | GPL-2.0-only |
| [Solstice-Pod-Linux](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux) | SP8096 device tree, kernel patches and Debian image | GPL-2.0-only (kernel sources) |
| TC358840 RFC v2 by Armin Weiss and Hans Verkuil | HDMI-in bridge driver, applied at build time | GPL-2.0 |
| [Solstice-Pod-Android](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Android) and [Solstice Pod Hub](https://notadeviamameatpopsicle.github.io/Solstice-Pod-Hub/) | Hardware documentation, flashing know-how | Apache-2.0 |
| [erikb-lab/solstice-pod-gen3-androidtv](https://github.com/erikb-lab/solstice-pod-gen3-androidtv) | Original pod research, TWRP used for the backup | MIT |
| [µStreamer](https://github.com/pikvm/ustreamer) from the [PiKVM](https://pikvm.org/) project | MJPEG video streaming | GPL-3.0 |
| [kvmd](https://github.com/pikvm/kvmd) from the PiKVM project | KVM web UI and daemon, installed from its own source | GPL-3.0 |
| [Tesseract](https://github.com/tesseract-ocr/tesseract) | OCR, from Debian packages | Apache-2.0 |
| [ESP-KVM](https://github.com/espkvm/espkvm) | Feature ideas for the roadmap (no code used) | Apache-2.0 |

Project names are used only to give credit. This project is not affiliated with or
endorsed by PiKVM, ESP-KVM or Mersive.
