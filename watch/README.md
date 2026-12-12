# Crash watcher

Alerts your phone (through [ntfy](https://ntfy.sh)) when the KVM target crashes.

- **Screen:** every 60 s, if the HDMI bridge sees a signal, kvmd takes a snapshot with OCR and the text is checked for panic markers ("Kernel panic", "Call Trace", "BUG:", "Oops", RCU stalls...). A Linux crash unblanks the console, so an idle blanked screen (no signal) is skipped and costs nothing. The alert includes a screenshot.
- **Network logs:** a UDP listener for netconsole (port 6666) and, optionally, plain syslog (514). Every line goes to the pod's journal (`journalctl -u solsticekvm-watch`). Panic lines raise an alert with the following 5 s of log.

- **Dashcam:** while the target shows a picture, a frame is kept every 5 s in RAM (`/run/solsticekvm/dashcam`, the last 5 minutes). A crash alert copies them to `/var/lib/solsticekvm/incidents/` (last 3 incidents kept), so you can see what led up to it. The streamer must run for this, so it costs about a third of a core while there is a signal. Set `DASHCAM_INTERVAL=0` to turn it off.
- **Schedules:** `SCHEDULE_WAKE` and `SCHEDULE_POWERKEY` in `solsticekvm.conf` (systemd `OnCalendar` format, e.g. `"Sun *-*-* 01:50"`). Then run `sudo ./watch/watch.sh schedule`. Missed runs are never sent late. `watch/kvm-action.sh wake|powerkey` presses the buttons by hand.

kvmd lets root in over its UNIX socket without a password, so the watcher and the schedules keep working with two-factor login on.

Install (needs kvmd and `kvmd/kvmd-extras.sh ocr`):

    sudo ./watch/watch.sh install
    sudoedit /etc/solsticekvm/solsticekvm.conf   # NTFY_URL=https://ntfy.sh/<a long random topic> or your own server
    sudo systemctl restart solsticekvm-watch
    sudo ./watch/watch.sh test               # prints the screen's OCR text and sends a test notification

On the target, netconsole sends kernel messages (including the last lines of a panic) to the pod:

    modprobe netconsole netconsole=@/<target-nic>,6666@<pod-ip>/

On Unraid, that line goes in `/boot/config/go` to survive reboots. Unraid's **Settings > Syslog Server > Remote syslog server** is the no-install alternative (set `SYSLOG_PORT=514` in `solsticekvm.conf`), but it misses the final panic lines.
