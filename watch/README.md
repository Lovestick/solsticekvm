# Crash watcher

Alerts your phone (through [ntfy](https://ntfy.sh)) when the KVM target crashes.

- **Screen:** every 60 s, if the HDMI bridge sees a signal, kvmd takes a snapshot with OCR and the text is checked for panic markers ("Kernel panic", "Call Trace", "BUG:", "Oops", RCU stalls...). A Linux crash unblanks the console, so an idle blanked screen (no signal) is skipped and costs nothing. The alert includes a screenshot.
- **Network logs:** a UDP listener for netconsole (port 6666) and, optionally, plain syslog (514). Every line goes to the pod's journal (`journalctl -u solsticekvm-watch`). Panic lines raise an alert with the following 5 s of log.

Install (needs kvmd and `kvmd/kvmd-extras.sh ocr`):

    sudo ./watch/watch.sh install
    sudoedit /etc/solsticekvm/solsticekvm.conf   # NTFY_URL=https://ntfy.sh/<a long random topic> or your own server
    sudo systemctl restart solsticekvm-watch
    sudo ./watch/watch.sh test               # prints the screen's OCR text and sends a test notification

On the target, netconsole sends kernel messages (including the last lines of a panic) to the pod:

    modprobe netconsole netconsole=@/<target-nic>,6666@<pod-ip>/

On Unraid, that line goes in `/boot/config/go` to survive reboots. Unraid's **Settings > Syslog Server > Remote syslog server** is the no-install alternative (set `SYSLOG_PORT=514` in `solsticekvm.conf`), but it misses the final panic lines.
