#!/bin/bash
# Bring up HDMI capture on the SP8096: load the bridge and CAMSS drivers, load a
# 1080p60-max EDID, wait for the source to lock, build the CAMSS media graph and
# set UYVY at the source's resolution (1080p normally, but BIOS and boot screens
# often send 640x480, 720x400 or 1024x768) on the capture node. Prints the
# capture node, links it to /dev/kvm-video and writes the resolution (WxH) to
# /run/solsticekvm/resolution for the streamer. Run as root. Safe to run again
# (it resets the graph).
#
#   hdmi-setup.sh [EDID.bin]
#   SKIP_EDID=1 hdmi-setup.sh   re-lock after a resolution change without
#                               reloading the EDID (which would toggle hotplug)
#
# EDID default: /usr/local/share/solsticekvm/edid-1080p60.bin (make it with
# hdmi-id-probe/make-audio-test-edid.py from Solstice-Pod-Linux). The bridge has
# no interrupt wired, so the EDID must be loaded while the HDMI cable is in:
# that is what asserts hotplug and makes the source send a signal.
set -euo pipefail

EDID=${1:-/usr/local/share/solsticekvm/edid-1080p60.bin}
V4L2CTL=${V4L2CTL:-v4l2-ctl}
MEDIACTL=${MEDIACTL:-media-ctl}
LOCK_WAIT=${LOCK_WAIT:-20}

die() { echo "hdmi-setup: $*" >&2; exit 1; }
[ -n "${SKIP_EDID:-}" ] || [ -r "$EDID" ] || die "EDID not found: $EDID"

modprobe qcom_camss
modprobe tc358840

find_node() {  # find_node CLASS-GLOB NAME-REGEX -> /dev/NODE
	local n
	for n in /sys/class/video4linux/$1; do
		[ -e "$n/name" ] && grep -qE "$2" "$n/name" && { echo "/dev/$(basename "$n")"; return 0; }
	done
	return 1
}

SD=""; VD=""
for _ in $(seq 10); do
	SD=$(find_node 'v4l-subdev*' '^tc358840') && VD=$(find_node 'video*' '^msm_vfe0_video0$') && break
	sleep 1
done
[ -n "$SD" ] || die "tc358840 subdevice did not appear"
[ -n "$VD" ] || die "CAMSS capture node did not appear"
MD=""
for m in /sys/bus/media/devices/media*; do
	grep -qi "camera subsystem" "$m/model" 2>/dev/null && MD="/dev/$(basename "$m")"
done
[ -n "$MD" ] || die "CAMSS media device not found"
BRIDGE=$(cat "/sys/class/video4linux/$(basename "$SD")/name")

[ -n "${SKIP_EDID:-}" ] || "$V4L2CTL" -d "$SD" --set-edid="file=$EDID,format=raw"

W=0; H=0
for _ in $(seq "$LOCK_WAIT"); do
	read -r W H < <("$V4L2CTL" -d "$SD" --query-dv-timings 2>/dev/null |
		awk '/Active width:/{w=$3} /Active height:/{h=$3} END{print w+0, h+0}') || true
	[ "${W:-0}" -gt 0 ] && [ "${H:-0}" -gt 0 ] && break
	sleep 1
done
[ "${W:-0}" -gt 0 ] && [ "${H:-0}" -gt 0 ] || die "no HDMI signal after ${LOCK_WAIT}s (source off or asleep?)"
"$V4L2CTL" -d "$SD" --set-dv-bt-timings query >/dev/null
FMT="UYVY8_1X16/${W}x${H} field:none"

M() { "$MEDIACTL" -d "$MD" "$@"; }
M -r
M -l "\"$BRIDGE\":0->\"msm_csiphy0\":0[1]"
M -l '"msm_csiphy0":1->"msm_csid0":0[1]'
M -l '"msm_csid0":1->"msm_ispif0":0[1]'
M -l '"msm_ispif0":1->"msm_vfe0_rdi0":0[1]'
for e in "\"$BRIDGE\":0" '"msm_csiphy0":0' '"msm_csid0":0' '"msm_ispif0":0' '"msm_vfe0_rdi0":0'; do
	M -V "$e[fmt:$FMT]"
done
"$V4L2CTL" -d "$VD" --set-fmt-video=width=$W,height=$H,pixelformat=UYVY

ln -sfn "$VD" /dev/kvm-video
mkdir -p /run/solsticekvm
echo "${W}x${H}" > /run/solsticekvm/resolution
echo "$VD"
