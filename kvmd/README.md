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

## Space for /opt/kvmd

The pod's `/` is only 2 GB. Its spare `userdata` partition (`/dev/mmcblk0p46`, about 7 GB,
left over from the stock firmware) holds kvmd and the virtual media image. Check it with
`lsblk -f`. If it holds stock data you don't need, `sudo mkfs.ext4 -L kvmdata /dev/mmcblk0p46`
erases it. Then mount it before `install`:

    sudo mkdir -p /srv/userdata /opt/kvmd
    echo '/dev/mmcblk0p46 /srv/userdata ext4 defaults,nofail 0 2' | sudo tee -a /etc/fstab
    sudo mount /srv/userdata && sudo mkdir -p /srv/userdata/kvmd
    echo '/srv/userdata/kvmd /opt/kvmd none bind,nofail,x-systemd.requires-mounts-for=/srv/userdata 0 0' | sudo tee -a /etc/fstab
    sudo mount /opt/kvmd

`nofail` keeps the pod booting if the partition is missing. The fallback page then starts
instead of kvmd.

## Extras (`kvmd-extras.sh`)

- `ocr`: libtesseract and English data (about 55 MB on /). Enables kvmd's "select text from screen" and the crash watcher (`watch/`).
- `vnc`: kvmd-vnc on port 5900. Log in with a kvmd user over VeNCrypt (TigerVNC works; plain VNC passwords stay off).
- `wol [MAC [BROADCAST [NAME]]]`: a Wake-on-LAN button in kvmd's GPIO menu. Without arguments it uses `TARGET_MAC`, `TARGET_BROADCAST` and `TARGET_NAME` from `/etc/solsticekvm/solsticekvm.conf`. Given arguments are saved there. The MAC stays on the pod.
- `powerkey`: a "Power key" button in the same menu (asks for confirmation). It taps the USB keyboard Power key, which most OSes treat as a short press of the power button: a clean shutdown or a prompt. Linux handles it through logind or acpid; check what your target does before relying on it.
- `nbd`: virtual media from the network. In kvmd's Drive menu, give an `http(s)://` or `sftp://` URL to an ISO or disk image and the target boots from it directly, with nothing copied to the pod. The HTTP server must answer Range requests with `206 Partial Content`: nginx, Caddy and Apache do; `python3 -m http.server` does not, and the target then sees a disc of zeros. It loads the kernel's `nbd` module (16 devices; kvmd uses `/dev/nbd15`), adds paramiko, and runs kvmd-nbd with `CAP_SYS_ADMIN` (a stock kernel needs it for the NBD ioctls). Two kvmd patches: `kvmd-nbd-optional-remotes.patch` leaves out the SMB remote (pysmbc, not installed) and the NFS remote (kvmd binds libnfs 6; Debian bookworm has 4), and `kvmd-pidfd-nonblock.patch` works around kvmd's Python having no `os.PIDFD_NONBLOCK`.
- `metrics`: kvmd's Prometheus metrics at `https://<pod>/api/export/prometheus/metrics` without a login. They are read-only (temperatures, HID, video and drive state), but anyone on the network can read them. Scrape with TLS verification off for the self-signed certificate, or leave this off and scrape with basic auth as a kvmd user.
- `config`: re-apply the repo's `main.yaml` (and `pod-throttled.sh`) to an existing install without rebuilding kvmd.
- `totp`: two-factor login with kvmd's built-in TOTP. Run it yourself over SSH, because it prints a QR code for your authenticator app. Afterwards, type your password followed by the 6-digit code with no space, in both the web UI and VNC.
- `remove ocr|vnc|wol|powerkey|totp|nbd|metrics` undoes each.
