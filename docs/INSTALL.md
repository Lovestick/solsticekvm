# Install guide

The short version is in the [README](../README.md#setting-it-up). This is the full procedure.

## What you need

- A Mersive Solstice Pod Gen3 (SP8096) **with its heatsink fitted**.
- PoE+ (802.3at) or the pod's power supply, plus a wired network.
- An HDMI cable from the target machine to the pod's **front HDMI input**, and a USB-C
  cable from the pod's **front USB-C port** to the target (keyboard, mouse, virtual media).
- A Linux PC with `fastboot` and `adb` for the one-time flashing, and Docker if you build
  the kernel yourself.
- The first entry to fastboot needs the case opened to reach the internal VOL- button
  (see the [Solstice Pod Hub](https://notadeviamameatpopsicle.github.io/Solstice-Pod-Hub/)).

## Steps

Every step can be undone. Read [Safety](TECHNICAL.md#safety) first.

1. **Back up the pod.** Take a full factory backup from a RAM-booted TWRP before writing
   anything: [docs/backup.md](backup.md).
2. **Install Debian.** Flash the
   [Solstice-Pod-Linux](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux)
   Debian 12 image to `boot` and `system`, following its guide. Log in as `pod` and
   **change the default password**.
3. **Install the KVM kernel.** Build it ([kernel/README.md](../kernel/README.md)), RAM-boot it
   once with `fastboot boot`, then flash it ([install/README.md](../install/README.md#2-kernel-the-boot-partition)).
   It adds HDMI-in and the USB gadget, and it disables two drivers that froze this SoC at boot.
4. **Make room for kvmd.** `/` is only 2 GB, so mount the spare `userdata` partition at
   `/opt/kvmd` ([how](../kvmd/README.md#space-for-optkvmd)).
5. **Run the installer** from a checkout on the pod:

       sudo apt-get install -y git
       git clone https://github.com/Lovestick/solsticekvm && cd solsticekvm
       sudo ./setup.sh install            # writes /etc/solsticekvm/solsticekvm.conf on first run
       sudoedit /etc/solsticekvm/solsticekvm.conf   # TARGET_NAME, TARGET_MAC, NTFY_URL, EXTRAS="ocr vnc powerkey nbd metrics watch"
       sudo ./setup.sh install            # again, to add the extras you listed
       sudo reboot

   It pins the network card's MAC (the NIC has no fixed MAC of its own, so the IP could
   change), builds and installs the SolsticeKVM base (the fallback page) on the pod, then installs
   kvmd and makes it the boot default, adds pod health, and installs the extras listed in
   `EXTRAS`. Then open `https://<pod>/` and log in as `admin` with the password in
   `/root/kvmd-admin-password`. Change it with `sudo kvmd-htpasswd set admin`
   ([all logins and resets](LOGIN.md)).
   Optional: `sudo ./kvmd/kvmd-extras.sh totp` for two-factor login.
6. **Update later** with `sudo ./setup.sh update`. It pulls the new code and reinstalls only
   what changed. If kvmd doesn't come back afterwards, it restores the previous kvmd and
   checkout. `sudo ./setup.sh status` shows the state.

<details><summary>Manual install, step by step</summary>

- Base: [install/README.md](../install/README.md#1-userland-the-pods-debian) (cross-built bundle), or `sudo ./install/build-native.sh --start` on the pod.
- kvmd: `sudo ./kvmd/kvmd-trial.sh install && sudo ./kvmd/kvmd-trial.sh default`, then reboot ([kvmd/README.md](../kvmd/README.md)).
- Health: `sudo ./health/health.sh install` ([health/README.md](../health/README.md)).
- Extras: `kvmd-extras.sh wol|vnc|ocr|powerkey|totp` ([kvmd/README.md](../kvmd/README.md#extras-kvmd-extrassh)), and `watch/watch.sh install` and `schedule` ([watch/README.md](../watch/README.md)).

</details>

Copy files to the pod with Unix line endings. On Windows, use `git -c core.autocrlf=false`
or `git archive`.

## Remote access

Don't expose the pod to the internet. Reach it through a VPN that routes to your LAN
(WireGuard, Tailscale or similar). kvmd's HTTPS and login then work as they do at home.
