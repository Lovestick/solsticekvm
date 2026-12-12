# Pod health

Keeps the pod working when nobody is near it. Install with `sudo ./health/health.sh install`, then reboot once.

| Piece | File on the pod | What it does |
| --- | --- | --- |
| Persistent journal | `/etc/systemd/journald.conf.d/solsticekvm.conf` | Logs survive reboots (`journalctl -b -1`; the pod has no RTC, so `--list-boots` can show only the current boot). Flushed every 15 s, capped at 48 MB and always leaving 150 MB free on the small root partition |
| Hardware watchdog | `/etc/systemd/system.conf.d/solsticekvm-watchdog.conf` | systemd pets the SoC watchdog. A hang longer than 30 s resets the pod, and a reboot that hangs is reset after 2 min |
| Reboot on panic | `/etc/sysctl.d/90-solsticekvm.conf` | `kernel.panic = 10`, so a panic reboots instead of freezing |
| Capture health check | `solsticekvm-capture-health.timer` + `capture-health.sh` | Every 30 s: if the HDMI bridge has a 1080p signal but the running streamer (kvmd's or the SolsticeKVM one) reports no source twice in a row, it rebuilds the capture graph and restarts that streamer. A source that is off or blanked shows no signal at the bridge and is left alone |

After a crash, the kernel's last messages are in `/var/lib/systemd/pstore` (ramoops). Tested: a forced panic with auto-reboot off came back over SSH in 49 s via the watchdog.

`sudo ./health/health.sh status` shows the watchdog, journal and capture state. `uninstall` removes everything (reboot to disarm the watchdog).

The watchdog only helps if the pod boots cleanly after a reset. Warm reboots used to stall on this SoC until `rmtfs_mem` and Venus were disabled (see `kernel/`).
