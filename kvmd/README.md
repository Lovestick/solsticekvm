# PiKVM's kvmd on the pod (trial)

Background and findings: [docs/kvmd-spike.md](../docs/kvmd-spike.md).

`kvmd-trial.sh` installs upstream kvmd next to the SolsticeKVM page without replacing it:

| Command | What it does |
| --- | --- |
| `sudo ./kvmd/kvmd-trial.sh install` | Debian packages, Python 3.14 (uv) and a venv in `/opt/kvmd`, kvmd 4.244, config, udev rule, systemd units. Replaces PiKVM's default `admin/admin` with a random password in `/root/kvmd-admin-password`. Starts nothing. Needs about 1.2 GB for `/opt/kvmd` (on the pod, the spare userdata partition mounted there with `nofail`) and 500 MB on `/` for packages. Takes a while on the pod (some Python packages compile). |
| `sudo ./kvmd/kvmd-trial.sh start` | Stops the SolsticeKVM stream and page, starts kvmd and kvmd-nginx (HTTPS on 443, self-signed). kvmd writes to the SolsticeKVM USB gadget, which keeps running: tearing a gadget down at runtime hung the pod's kernel, so the trial doesn't use `kvmd-otg`. |
| `sudo ./kvmd/kvmd-trial.sh stop` | Stops kvmd, starts the SolsticeKVM services again. |
| `sudo ./kvmd/kvmd-trial.sh uninstall` | Removes everything `install` added except the Debian packages. |

The kvmd units are never enabled, so a reboot always comes back as the SolsticeKVM page.
`solsticekvm-capture.service` (HDMI-in setup) is shared by both.

Files: `main.yaml` (pod platform config), `99-kvmd-pod.rules` (HID device names),
`tmpfiles.conf`, `units/`.

Tested on a clean Ubuntu 24.04 container (x86): install, re-run, login with the random
password (admin/admin refused), nginx config, uninstall. Not yet run on the pod.
