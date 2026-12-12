# PiKVM's kvmd on the pod (trial)

Background and findings: [docs/kvmd-spike.md](../docs/kvmd-spike.md).

`kvmd-trial.sh` installs upstream kvmd and makes it the pod's KVM, keeping the SolsticeKVM page as fallback:

| Command | What it does |
| --- | --- |
| `sudo ./kvmd/kvmd-trial.sh install` | Debian packages, Python 3.14 (uv) and a venv in `/opt/kvmd`, kvmd 4.244, ustreamer 6.67 with `ustreamer-skip-unchanged.patch`, config, udev rule, systemd units. Replaces PiKVM's default `admin/admin` with a random password in `/root/kvmd-admin-password`. Starts nothing. Needs about 1.2 GB for `/opt/kvmd` (on the pod, the spare userdata partition mounted there with `nofail`) and 500 MB on `/` for packages. |
| `sudo ./kvmd/kvmd-trial.sh default` | From the next boot, `kvmd-otg` builds the USB gadget (keyboard, absolute mouse, virtual media; the controller has no endpoint left for a relative mouse) and kvmd + kvmd-nginx serve HTTPS on 443. Creates a 4 GB sparse ext4 file for virtual media images, loop-mounted at `/var/lib/kvmd/msd`. Then reboot. |
| `sudo ./kvmd/kvmd-trial.sh undefault` | From the next boot, the SolsticeKVM gadget, stream and page again. Then reboot. |
| `sudo ./kvmd/kvmd-trial.sh uninstall` | After `undefault` and a reboot: removes everything `install` and `default` added except the Debian packages. |

Switching always takes a reboot: the gadget is built once at boot and never torn down,
because removing gadget functions at runtime hung the pod's kernel. While kvmd is the
default, a drop-in (`solsticekvm-fallback.conf`) still starts the SolsticeKVM gadget and
page if kvmd's data area didn't mount or `kvmd-otg` failed (`kvmd-fallback.service`), so the pod always comes up as a KVM.
`solsticekvm-capture.service` (HDMI-in setup) is shared by both.

Files: `main.yaml` (pod platform config), `99-kvmd-pod.rules` (HID device names),
`tmpfiles.conf`, `units/`.

On the pod since 2026-12-12 (kvmd default, streamer patch). The kvmd-otg gadget and virtual
media were added after that and need one reboot to take effect.

## Extras (`kvmd-extras.sh`)

- `ocr`: libtesseract and English data (about 30 MB on /). Enables kvmd's "select text from screen" and the crash watcher (`watch/`).
- `vnc`: kvmd-vnc on port 5900. Log in with a kvmd user over VeNCrypt (TigerVNC works; plain VNC passwords stay off).
- `wol MAC [BROADCAST] [NAME]`: a Wake-on-LAN button in kvmd's GPIO menu. The MAC stays in `/etc/kvmd/override.d` on the pod.
- `remove ocr|vnc|wol` undoes each.
