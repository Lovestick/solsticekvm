#!/bin/bash
# Capture health check, run every 30 s by solsticekvm-capture-health.timer.
# If the HDMI bridge has a 1080p signal but the running streamer reports no
# source twice in a row, rebuild the capture graph (hdmi-setup.sh) and restart
# whichever streamer is active (kvmd's or the SolsticeKVM one). A source that is
# off, asleep or blanked shows no signal at the bridge and is left alone.
#   capture-health.sh          check (and repair if needed)
#   capture-health.sh --status print what it sees, change nothing
set -uo pipefail
L=/usr/local/lib/solsticekvm
export LD_LIBRARY_PATH=$L/lib
V4L2CTL=$L/v4l2-ctl
STATE=/run/solsticekvm-capture-health
log() { echo "capture-health: $*"; }

sd=""
for n in /sys/class/video4linux/v4l-subdev*; do
	grep -q '^tc358840' "$n/name" 2>/dev/null && sd=/dev/$(basename "$n") && break
done
[ -n "$sd" ] || { log "no tc358840 subdevice"; exit 0; }
"$V4L2CTL" -d "$sd" --query-dv-timings 2>/dev/null | grep -q 'Active width: 1920' && signal=1 || signal=0

if systemctl -q is-active kvmd.service; then
	unit=kvmd.service
	# kvmd only runs ustreamer while someone watches; no socket means nothing to check.
	json=$(curl -s --max-time 3 --unix-socket /run/kvmd/ustreamer.sock http://localhost/state 2>/dev/null) || json=""
elif systemctl -q is-active solsticekvm-stream.service; then
	unit=solsticekvm-stream.service
	json=$(curl -s --max-time 3 http://127.0.0.1:8080/state 2>/dev/null) || json=""
else
	unit=""; json=""
fi
if [ -z "$json" ]; then online=idle
elif echo "$json" | grep -o '"source": {"resolution": {[^}]*}, "online": [a-z]*' | grep -q 'true$'; then online=yes
else online=no; fi

if [ "${1:-}" = --status ]; then
	echo "bridge=$sd signal=$signal streamer=${unit:-none} source_online=$online misses=$(cat $STATE 2>/dev/null || echo 0)"
	exit 0
fi

if [ "$signal" = 1 ] && [ "$online" = no ]; then
	misses=$(( $(cat $STATE 2>/dev/null || echo 0) + 1 ))
	echo $misses > $STATE
	[ $misses -ge 2 ] || { log "signal present but streamer offline (1st time), checking again"; exit 0; }
	log "signal present but $unit reports no source twice: rebuilding capture"
	systemctl stop "$unit"
	if V4L2CTL=$V4L2CTL MEDIACTL=$L/media-ctl /bin/bash $L/hdmi-setup.sh; then log "capture rebuilt"
	else log "hdmi-setup.sh failed"; fi
	systemctl start "$unit"
	# kvmd-nginx Requires= kvmd, so stopping kvmd stopped it too.
	[ "$unit" != kvmd.service ] || systemctl start kvmd-nginx.service
	rm -f $STATE
else
	rm -f $STATE
fi
