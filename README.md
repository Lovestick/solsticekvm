# solsticekvm

Turn a retired **Mersive Solstice Pod Gen3 (SP8096)** into a network **IP-KVM**:

- **Video in:** front HDMI input (Toshiba TC358840 -> Qualcomm CAMSS), 1080p60 + stereo audio on mainline Linux 6.12.
- **Keyboard/mouse out:** front USB-C port as a USB HID gadget (configfs `f_hid`), plugged into the machine being controlled.
- **Network + power:** single PoE+ cable.
- **HDMI outputs** stay free for a local dashboard or, later, a retro-gaming mode.
- **Software:** [PiKVM's kvmd](https://github.com/pikvm/kvmd) web UI on Debian 12, with pod-specific setup and extras.

Built on the community SP8096 work:
[Solstice-Pod-Linux](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux),
[Solstice-Pod-Android](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Android),
[Solstice Pod Hub](https://notadeviamameatpopsicle.github.io/Solstice-Pod-Hub/), and
[erikb-lab/solstice-pod-gen3-androidtv](https://github.com/erikb-lab/solstice-pod-gen3-androidtv).
This project is unaffiliated with Mersive.

## What you get

- **PiKVM's web UI (kvmd)** over HTTPS with a login: live video, keyboard and mouse, paste as
  keystrokes, shortcuts, virtual media (boot the target from an ISO or image, uploaded or straight
  from an HTTP/NFS/SFTP URL), screenshots
  and the mouse jiggler. The old SolsticeKVM page stays as an automatic fallback.
- **Pod health:** hardware watchdog, reboot on kernel panic, logs kept across reboots and a
  capture check that rebuilds the HDMI pipeline if the stream loses a live signal.
- **Optional extras:** Wake-on-LAN button, VNC server, text recognition (OCR) and a crash
  watcher that sends phone alerts through [ntfy](https://ntfy.sh) when the target shows a
  kernel panic or sends one over netconsole.
- **Not yet:** hardware H.264 (parked, see [issue 10](https://github.com/Lovestick/solsticekvm/issues/10)).
  Video is MJPEG at 15 fps by default, with unchanged frames skipped to keep the SoC cool.

## What you need

- A Mersive Solstice Pod Gen3 (SP8096) **with its heatsink fitted**.
- PoE+ (802.3at) or the pod's power supply, plus a wired network.
- An HDMI cable from the target machine to the pod's **front HDMI input**, and a USB-C
  cable from the pod's **front USB-C port** to the target (keyboard, mouse, virtual media).
- A Linux PC with `fastboot` and `adb` for the one-time flashing, and Docker if you build
  the kernel yourself.
- The first entry to fastboot needs the case opened to reach the internal VOL- button
  (see the [Solstice Pod Hub](https://notadeviamameatpopsicle.github.io/Solstice-Pod-Hub/)).

## Install guide

Every step can be undone. Read [Safety](#safety) first.

1. **Back up the pod.** Take a full factory backup from a RAM-booted TWRP before writing
   anything: [docs/backup.md](docs/backup.md).
2. **Install Debian.** Flash the
   [Solstice-Pod-Linux](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux)
   Debian 12 image to `boot` and `system`, following its guide. Log in as `pod` and
   **change the default password**.
3. **Install the KVM kernel.** Build it ([kernel/README.md](kernel/README.md)), RAM-boot it
   once with `fastboot boot`, then flash it ([install/README.md](install/README.md#2-kernel-the-boot-partition)).
   It adds HDMI-in and the USB gadget, and it disables two drivers that froze this SoC at boot.
4. **Make room for kvmd.** `/` is only 2 GB, so mount the spare `userdata` partition at
   `/opt/kvmd` ([how](kvmd/README.md#space-for-optkvmd)).
5. **Run the installer** from a checkout on the pod:

       sudo apt-get install -y git
       git clone https://github.com/Lovestick/solsticekvm && cd solsticekvm
       sudo ./setup.sh install            # writes /etc/solsticekvm/solsticekvm.conf on first run
       sudoedit /etc/solsticekvm/solsticekvm.conf   # TARGET_NAME, TARGET_MAC, NTFY_URL, EXTRAS="ocr vnc powerkey nbd watch"
       sudo ./setup.sh install            # again, to add the extras you listed
       sudo reboot

   It pins the network card's MAC (the NIC has no fixed MAC of its own, so the IP could
   change), builds and installs the SolsticeKVM base (the fallback page) on the pod, then installs
   kvmd and makes it the boot default, adds pod health, and installs the extras listed in
   `EXTRAS`. Then open `https://<pod>/` and log in as `admin` with the password in
   `/root/kvmd-admin-password`. Change it with `sudo /opt/kvmd/venv/bin/kvmd-htpasswd set admin`.
   Optional: `sudo ./kvmd/kvmd-extras.sh totp` for two-factor login.
6. **Update later** with `sudo ./setup.sh update`. It pulls the new code and reinstalls only
   what changed. If kvmd doesn't come back afterwards, it restores the previous kvmd and
   checkout. `sudo ./setup.sh status` shows the state.

<details><summary>Manual install, step by step</summary>

- Base: [install/README.md](install/README.md#1-userland-the-pods-debian) (cross-built bundle), or `sudo ./install/build-native.sh --start` on the pod.
- kvmd: `sudo ./kvmd/kvmd-trial.sh install && sudo ./kvmd/kvmd-trial.sh default`, then reboot ([kvmd/README.md](kvmd/README.md)).
- Health: `sudo ./health/health.sh install` ([health/README.md](health/README.md)).
- Extras: `kvmd-extras.sh wol|vnc|ocr|powerkey|totp` ([kvmd/README.md](kvmd/README.md#extras-kvmd-extrassh)), and `watch/watch.sh install` and `schedule` ([watch/README.md](watch/README.md)).

</details>

Copy files to the pod with Unix line endings. On Windows, use `git -c core.autocrlf=false`
or `git archive`.

## Configuration

PiKVM has no settings page for its configuration. The web UI changes only per-session
things (stream quality and fps, keyboard and mouse options) and runs actions (GPIO
buttons, virtual media uploads). Everything else is YAML, edited over SSH:

| What | Where | Apply with |
| --- | --- | --- |
| kvmd settings (stream, HID, GPIO, OCR, VNC...) | `/etc/kvmd/override.yaml` or a file in `/etc/kvmd/override.d/`. Never edit `main.yaml`, which the installer owns | `sudo systemctl restart kvmd kvmd-nginx` |
| kvmd users and passwords | `sudo /opt/kvmd/venv/bin/kvmd-htpasswd list / set / del` | immediate |
| Your site's target, Wake-on-LAN and alert settings | `/etc/solsticekvm/solsticekvm.conf` (template: [install/solsticekvm.conf.example](install/solsticekvm.conf.example)) | `kvmd-extras.sh wol`, `systemctl restart solsticekvm-watch` |
| Fallback page access code | `/etc/solsticekvm/token` | `systemctl restart solsticekvm-web` |

Check a kvmd change before restarting with `sudo /opt/kvmd/venv/bin/kvmd -m`, which prints
the merged config or the error.

## Remote access

Don't expose the pod to the internet. Reach it through a VPN that routes to your LAN
(WireGuard, Tailscale or similar). kvmd's HTTPS and login then work as they do at home.

## Status

| Piece | State |
| --- | --- |
| Fastboot access, factory backup | Done ([docs/backup.md](docs/backup.md)) |
| Linux 6.12.22 KVM kernel (HDMI-in, USB gadget, boot-freeze fixes) | Done, flashed as default boot |
| kvmd web UI, virtual media, fallback page | Done |
| Watchdog, persistent logs, capture health | Done |
| Wake-on-LAN, VNC, OCR, crash alerts | Done |
| Hardware H.264 (Venus) | Parked ([issue 10](https://github.com/Lovestick/solsticekvm/issues/10)) |
| Retro-gaming / dashboard mode on HDMI out | Later |

What's next: [docs/ROADMAP.md](docs/ROADMAP.md).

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

## Safety

- Never flash an unsigned boot image; always `fastboot boot` (RAM-boot) a new image first.
- Never overwrite `persist`, `modem`, `bluetooth`/`bt_firmware`, `modemst1/2`, `fsg`, `aboot`.
- Run with the heatsink seated. Without it the SoC hit 82 °C within seconds under load.
- Default Debian login on the community images is `pod`/`pod`: change it before exposing a KVM.
- Never tear down the USB gadget while the pod runs (removing gadget functions live hung its kernel). Switching between kvmd and the fallback always takes a reboot.
- Keep site details (IPs, MACs, tokens, ntfy topics) in `/etc` on the pod, never in a fork of this repository.

No vendor blobs, firmware, or partition images are stored in this repository.

## License

GPL-3.0, see [LICENSE](LICENSE). Files that carry their own `SPDX-License-Identifier`
keep it: the kernel device-tree fragments in `kernel/` are GPL-2.0, as the Linux kernel
requires.
