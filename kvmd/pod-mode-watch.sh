#!/bin/bash
# Follow the HDMI source's resolution (BIOS and boot screens are often 640x480,
# 720x400 or 1024x768; the OS console is 1080p). Every 2 s, ask the bridge what
# it receives. When a new resolution has been seen twice in a row, rebuild the
# capture graph for it (without reloading the EDID) and stop ustreamer, which
# kvmd restarts with the new size (pod-ustreamer.sh). No signal changes nothing.
set -uo pipefail
L=/usr/local/lib/solsticekvm
export LD_LIBRARY_PATH=$L/lib
V4L2CTL=$L/v4l2-ctl
RES=/run/solsticekvm/resolution
log() { echo "mode-watch: $*"; }
# Stop ustreamer and wait (up to 3 s) until it has exited and let go of the capture node.
stop_streamer() {
	pkill -f '^/opt/kvmd/bin/ustreamer' || return 0
	for _ in $(seq 30); do pgrep -f '^/opt/kvmd/bin/ustreamer' >/dev/null || return 0; sleep 0.1; done
}

sd=""
for _ in $(seq 30); do
	for n in /sys/class/video4linux/v4l-subdev*; do
		grep -q '^tc358840' "$n/name" 2>/dev/null && sd=/dev/$(basename "$n") && break 2
	done
	sleep 2
done
[ -n "$sd" ] || { log "no tc358840 subdevice"; exit 1; }

seen=""; count=0
while sleep 2; do
	now=$("$V4L2CTL" -d "$sd" --query-dv-timings 2>/dev/null |
		awk '/Active width:/{w=$3} /Active height:/{h=$3} END{if (w>0 && h>0) print w "x" h}')
	cur=$(cat "$RES" 2>/dev/null || echo 1920x1080)
	if [ -z "$now" ] || [ "$now" = "$cur" ]; then seen=""; count=0; continue; fi
	if [ "$now" = "$seen" ]; then count=$((count + 1)); else seen=$now; count=1; fi
	[ $count -ge 2 ] || continue
	log "source changed $cur -> $now: rebuilding capture"
	for try in 1 2 3; do
		stop_streamer
		if SKIP_EDID=1 LOCK_WAIT=3 V4L2CTL=$V4L2CTL MEDIACTL=$L/media-ctl /bin/bash $L/hdmi-setup.sh >/dev/null; then
			log "capture now $(cat "$RES")"; break
		fi
		log "rebuild attempt $try failed"; sleep 1
	done
	stop_streamer   # kvmd restarts it with the size hdmi-setup wrote
	seen=""; count=0
done
