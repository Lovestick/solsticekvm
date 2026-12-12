# Spike: running PiKVM's kvmd on the pod

Date: 2026-12-12. Question: can PiKVM's `kvmd` replace our custom web page, given the pod's
capture (TC358840 -> CAMSS, ustreamer, MJPEG only, no Venus/H.264) and its USB HID gadget?

**Short answer: yes, very likely, and it's the better path.** Current kvmd runs fine off a
Raspberry Pi. What it needs from the pod is a newer Python, a small config, and a few
Pi-only parts switched off. Nothing found so far needs kvmd code changes.

## What was tested (cloud, not on the pod)

Upstream `pikvm/kvmd` 4.244 (2026-12-09) and `pikvm/ustreamer` 6.67, run from source on a
generic Ubuntu x86 container with Python 3.14 in a venv:

| Check | Result |
| --- | --- |
| Install Python deps from PyPI (aiohttp, dbus, systemd, evdev, gpiod, Xlib...) | OK, needs `libsystemd-dev libdbus-1-dev libglib2.0-dev pkg-config` to build two wheels |
| `kvmd -m` with the pod config in [`kvmd/main.yaml`](../kvmd/main.yaml) | Validates |
| `kvmd --run` with HID type `otg`, ATX and MSD off, no Pi tools | Starts; HID processes wait for `/dev/kvmd-hid-*`, health info soft-fails on missing `vcgencmd` |
| Streamer API | Reports `h264: false` when the ustreamer command has no H.264 sink, as wanted |
| nginx + login + web UI | Works after one config line change (below); UI loads in MJPEG mode |
| Memory | About 270 MB RSS summed over kvmd's processes (shared pages counted more than once), 32 MB nginx. Fine on 4 GB |

Not tested here: real capture, real HID gadget, CPU and temperature on the SoC.

## What has to change for the pod

1. **Python 3.14.** kvmd now requires Python >= 3.14. Debian 12 ships 3.11, which fails to
   even parse two kvmd files (3.12 parses all of them, but deeper API use is unchecked).
   Plan: a `uv`-managed Python 3.14 venv under `/opt/kvmd`, with systemd units, rather than
   Docker, so configfs, `/dev/video*` and `/dev/hidg*` need no container plumbing.
2. **nginx.** kvmd's generated config uses `http2 off;` (nginx >= 1.25.1). Debian 12 has
   1.22, so drop that line or use nginx.org's packages. HTTP/2 is off either way.
3. **USB gadget.** `kvmd-otg` builds the same configfs gadget our
   [`gadget/kvm-gadget.sh`](../gadget/kvm-gadget.sh) does (keyboard, absolute and relative
   mouse), plus mass storage, serial and USB network when enabled. It picks the first UDC
   automatically. Our script's `debug` mode stays as the fallback for when kvmd is stopped.
   The two must not run at once.
4. **udev names.** kvmd opens `/dev/kvmd-video` and `/dev/kvmd-hid-*`. See
   [`kvmd/99-kvmd-pod.rules`](../kvmd/99-kvmd-pod.rules); the video match needs the CAMSS
   node's name from the pod.
5. **Virtual media storage.** kvmd's MSD wants a dedicated mount marked
   `X-kvmd.otgmsd-root` in `/etc/fstab`, which it remounts read-only/read-write. A loopback
   ext4 image file (on eMMC or a USB drive) does this without repartitioning.
6. **Pi-only parts switched off:** `vcgencmd` (throttling display), `kvmd-tc358743` EDID
   service (written for the Pi's TC358743; TC358840 EDID needs its own check), ATX GPIO
   (no header; use the WoL plugin and HID power keys), OLED, fan, bootconfig, Janus/WebRTC
   (needs H.264).
7. **CPU temperature** comes from `thermal_zone0`; confirm that zone is a CPU sensor on the pod.

## Community ports: not recommended

- [kvmd-armbian](https://github.com/srepac/kvmd-armbian) pins kvmd **3.291**, about two
  years old, and its installer downloads packages with `wget --no-check-certificate`, some
  from a bare IP address. It also assumes Pi/Armbian board names.
- Better to install upstream kvmd from source with our own small config, as tested above.

## What we gain over the custom page

Today's custom page needed fixes for fit-to-window, keyboard focus, Alt handling and a bad
HID descriptor. kvmd already handles those, and adds: login with HTTPS (and 2FA), paste as
keystrokes with layouts, macros, Wake-on-LAN, virtual media (ISO/IMG), OCR of the screen,
mouse jiggler, absolute/relative mouse, VNC, IPMI/Redfish, Prometheus metrics. That covers
roadmap items 0.2, 1.1 to 1.4, 1.6 and 1.8 as configuration rather than new code.

What we give up: a small codebase we fully understand, and our own branding. kvmd is GPLv3,
which is fine for personal use.

## Recommendation

Adopt kvmd (roadmap Option A). Next step is a reversible on-pod trial, after the KVM
default-boot install is finished:

1. Install packages and the Python 3.14 venv under `/opt/kvmd` (nothing replaces existing files).
2. Stop the custom KVM services, start `kvmd-otg`, `kvmd`, `kvmd-nginx`.
3. Check video, keyboard and mouse against the target machine; measure CPU and temperature at 1080p30.
4. If it works, make kvmd the default boot services; if not, re-enable the custom page.

Each write on the pod needs an explicit OK first.
