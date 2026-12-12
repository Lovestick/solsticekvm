# solsticekvm feature roadmap

A guide, not a promise. Drafted 2026-12-12 after studying
[ESP-KVM](https://espkvm.io/) ([source](https://github.com/espkvm/espkvm),
[its roadmap](https://github.com/espkvm/espkvm/blob/main/ROADMAP.md)) and comparing with
[PiKVM](https://pikvm.org/). Priorities are judged by two things: how much a feature helps
in a homelab where the main target is an Unraid server, and how feasible it is on SP8096
hardware.

## Where we are

| Area | Today |
| --- | --- |
| Video | Front HDMI-in at 1080p60 (TC358840 -> CAMSS), streamed by ustreamer as MJPEG, 15 fps default with unchanged frames skipped |
| H.264 | Not available: the Venus codec driver is disabled for boot stability ([kernel/](../kernel/)) |
| Input | USB HID keyboard and mouse over the front USB-C port (configfs gadget) |
| UI | PiKVM kvmd (HTTPS + login, paste, virtual media, WoL, VNC, OCR); custom page kept as fallback |
| Boot | KVM is the default boot, with hardware watchdog and persistent logs |
| Alerts | Crash watcher (screen OCR + netconsole) to ntfy |

### What the hardware gives us (and doesn't)

- **Strengths over an ESP32-P4:** 4 Kryo cores and 4 GB RAM running full Debian, so any
  Linux tool is available (ffmpeg, tesseract, Tailscale, mosquitto clients, Python).
  HDMI-in carries stereo audio. Two free HDMI outputs. 16 GB eMMC. PoE+.
- **USB-C gadget is composite:** one cable can expose keyboard, mouse, mass storage,
  a serial port (ACM) and a USB network card (ECM/NCM) at the same time.
- **Weaknesses:** no hardware H.264 while Venus is disabled; no exposed GPIO header we know
  of, so ATX power control needs a USB add-on; eMMC is small for a library of ISOs.

## Strategic decision first: build our own UI, or port PiKVM's kvmd?

PiKVM's `kvmd` already does most of the list below (paste, virtual media, Wake-on-LAN,
ATX via GPIO plugins, macros, OCR, VNC, 2FA, IPMI/Redfish) and already uses ustreamer,
which we run today. Community ports run it on non-Pi Debian/Armbian boards
([kvmd-armbian](https://github.com/markuspm/kvmd-armbian),
[fruity-pikvm](https://jacobbar.github.io/fruity-pikvm)).

- **Option A, spike a kvmd port (recommended first step, about a day):** if kvmd runs on the
  pod with our gadget and capture device, most of Tier 1 comes free and we inherit a mature,
  audited-by-many web UI. Risk: kvmd assumes Pi-specific bits (EDID tooling, GPIO, its own
  OS layout), so some plugins need stubbing.
- **Option B, keep growing the custom page:** full control and a small codebase, but each
  feature below is ours to build and secure.

The tiers below apply either way; with Option A, many items become "configure" instead of
"build".

## Tier 0: foundation (do before adding features)

| # | Item | Why | Feasibility |
| --- | --- | --- | --- |
| 0.1 | KVM as default boot, services under systemd, restart on failure | A KVM must come back on its own | In progress |
| 0.2 | HTTPS (self-signed or own cert) and a real login replacing the URL token | Tokens leak in history and logs; ESP-KVM and PiKVM both ship login + TLS | Easy |
| 0.3 | Hardware watchdog + capture health check (restart ustreamer on signal loss) | No one is near the pod when it hangs | Easy |
| 0.4 | Resolution follow + EDID profile control | Target BIOS, Unraid console and GUI use different modes | Medium (TC358840 EDID via v4l2) |
| 0.5 | On-device log kept across reboots, downloadable from the UI | ESP-KVM idea; makes bug reports useful | Easy (persistent journald) |

## Tier 1: high value, feasible now

| # | Feature | Homelab value | Notes / feasibility | Seen in |
| --- | --- | --- | --- | --- |
| 1.1 | **Paste as keystrokes** + keyboard layout setting | Type long commands and passwords into the Unraid console | Easy, pure software | ESP-KVM, PiKVM |
| 1.2 | **Macros** (stored key sequences: BIOS boot menu key, Unraid safe mode, magic SysRq) | One click for things done under pressure | Easy | ESP-KVM, PiKVM |
| 1.3 | **Virtual media** (ISO as CD-ROM or IMG as flash drive) via `f_mass_storage` | Memtest, BIOS updates, rescue ISOs, netboot.xyz without walking to the rack | Medium. Store images on the pod or another host, **not** on the Unraid server being rescued. Unraid itself must still boot from its licensed USB stick (license is tied to the stick's GUID) | ESP-KVM, PiKVM |
| 1.4 | **Power without wiring:** Wake-on-LAN + HID System Power / Sleep / Wake keys | Turn the server on, or ask it to shut down cleanly, with no extra hardware | Easy (extra HID report descriptor for system control) | ESP-KVM (WoL), PiKVM (WoL) |
| 1.5 | **Screenshots + rolling "dashcam"** of the MJPEG stream, saved on events | See what the screen said before a crash | Easy: store JPEG frames, no re-encode; RAM ring buffer | ESP-KVM |
| 1.6 | **Screen watching + alerts** (blank screen, "Kernel panic", "Call Trace") to ntfy, webhook or Home Assistant | Know the server is stuck before you notice it's down | Medium: tesseract OCR on a downscaled frame every few seconds | ESP-KVM (text grid), PiKVM (OCR) |
| 1.7 | **Tailscale** for remote access, with its HTTPS certificate | Safe access from outside without port forwards | Easy: stock Debian package | ESP-KVM, PiKVM |
| 1.8 | **Mouse modes + jiggler** (absolute default, relative toggle, keep-awake nudge) | Some BIOSes need relative; jiggler stops lock screens | Easy | ESP-KVM, PiKVM |

## Tier 2: valuable, more work

| # | Feature | Homelab value | Notes / feasibility | Seen in |
| --- | --- | --- | --- | --- |
| 2.1 | **Serial console over the same USB-C** (ACM gadget) + browser terminal | Unraid console text even when video is odd; copy/paste of real text | Medium: add `console=ttyACM0` on the Unraid side | ESP-KVM (UART), PiKVM |
| 2.2 | **Netconsole / syslog receiver** with panic alerts | Captures the last kernel lines of a crash | Easy on the pod; one setting on Unraid | ESP-KVM |
| 2.3 | **HDMI audio** in the browser (ALSA -> Opus) | Hearing beep codes; nice to have for the gaming mode | Medium: TC358840 already delivers stereo | ESP-KVM, PiKVM |
| 2.4 | **Home Assistant via MQTT** (sensors, WoL/power buttons, camera entity) | Fits an existing homelab dashboard and automations | Medium | ESP-KVM |
| 2.5 | **Lower-bandwidth video:** software H.264 (x264 ultrafast at 720p) over WebRTC | Remote use over phone or slow links | Medium: CPU-bound; measure fps and SoC temperature. MJPEG stays the LAN default | ESP-KVM, PiKVM |
| 2.6 | **Mobile-friendly UI:** installable PWA, touch trackpad, on-screen keyboard | Fixing things from the couch or the road | Medium | ESP-KVM, PiKVM |
| 2.7 | **Local status on HDMI out** (address, capture state, temperature, QR code to the UI) | Our version of ESP-KVM's OLED, for free since the outputs are idle | Medium: a small kiosk or framebuffer page | ESP-KVM |
| 2.8 | **USB network card to the target** (ECM/NCM) | Out-of-band network to the server when its NIC config is broken | Easy to expose, medium to make useful | ESP-KVM (considered), PiKVM |
| 2.9 | **Scheduler** (cron for WoL, macros, power actions) | Power on for backups, off after | Easy once 1.2 and 1.4 exist | ESP-KVM |

## Tier 3: later or needs hardware

| # | Feature | Notes |
| --- | --- | --- |
| 3.1 | **ATX power/reset buttons + power-LED readback** | Needs a USB GPIO/relay board or a microcontroller plus optocouplers; or a smart plug via Home Assistant as a cruder hard reset |
| 3.2 | **Hardware H.264 again** | Try loading Venus as a module after boot finishes instead of at boot; only with a tested fallback, since it caused boot freezes |
| 3.3 | **Runbooks** (macros that wait for text on screen) | Builds on 1.2 and 1.6 |
| 3.4 | **Multi-user:** view-only accounts, one controller at a time, 2FA | More useful if the KVM is shared |
| 3.5 | **VNC server** | Native-client access; PiKVM has one in kvmd |
| 3.6 | **Multiple targets** through a KVM switch (TESmart over network, or a relay on its select button) | Only if more machines need console access |
| 3.7 | **Recording / timelapse to disk** | Builds on 1.5 |
| 3.8 | **Gamepad emulation** over the USB gadget | Ties into the retro-gaming mode, not the KVM |
| 3.9 | **Safe updates** of the KVM software (package or rootfs level, with rollback) | Kernel images stay manual: always `fastboot boot` test before flashing |

## Not planned

- **Exposing the KVM to the public internet.** Use Tailscale or WireGuard instead. ESP-KVM
  gives the same advice.
- **Wi-Fi and the rescue hotspot.** The pod runs on wired PoE; not worth the effort.

## Progress (2026-12-12)

Done: Tier 0 items 0.1, 0.2 (kvmd login + HTTPS), 0.3, 0.5; option A (kvmd adopted); 1.1, 1.2
(kvmd shortcuts), 1.3, 1.4 WoL (HID power keys not yet), 1.6, 1.8 jiggler, 2.2 receiver, 3.5 VNC.
Parked: 3.2 hardware H.264 ([issue 10](https://github.com/Lovestick/solsticekvm/issues/10)).
Not possible over USB: 2.1 serial console (the pod's USB controller has 3 IN endpoints, all used by
keyboard, mouse and virtual media). Deferred: 2.4 Home Assistant. Remote access: use an existing VPN
instead of 1.7.

## Suggested order

1. Tier 0 (default boot, login + HTTPS, watchdog).
2. Decide A or B with a one-day kvmd spike.
3. Paste, macros, Wake-on-LAN + HID power keys (cheap wins).
4. Virtual media.
5. Screen watching + alerts with screenshot dashcam.
6. Serial console and netconsole, then Home Assistant.
