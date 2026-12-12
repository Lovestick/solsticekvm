#!/bin/bash
# Bring up HDMI capture on the SP8096: load the bridge and CAMSS drivers, load a
# 1080p60-max EDID, wait for the source to lock, build the CAMSS media graph and
# set 1920x1080 UYVY on the capture node. Prints the capture node and links it
# to /dev/kvm-video. Run as root. Safe to run again (it resets the graph).
#
#   hdmi-setup.sh [EDID.bin]
#
# EDID default: /usr/local/share/solsticekvm/edid-1080p60.bin (make it with
# hdmi-id-probe/make-audio-test-edid.py from Solstice-Pod-Linux). The bridge has
# no interrupt wired, so the EDID must be loaded while the HDMI cable is in:
# that is what asserts hotplug and makes the source send a signal.
set -euo pipefail

EDID=${1:-/usr/local/share/solsticekvm/edid-1080p60.bin}
V4L2CTL=${V4L2CTL:-v4l2-ctl}
MEDIACTL=${MEDIACTL:-media-ctl}
FMT="UYVY8_1X16/1920x1080 field:none"
LOCK_WAIT=${LOCK_WAIT:-20}

die() { echo "hdmi-setup: $*" >&2; exit 1; }
[ -r "$EDID" ] || die "EDID not found: $EDID"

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

"$V4L2CTL" -d "$SD" --set-edid="file=$EDID,format=raw"

locked=""
for _ in $(seq "$LOCK_WAIT"); do
	if "$V4L2CTL" -d "$SD" --query-dv-timings 2>/dev/null | grep -q 'Active width: 1920'; then
		locked=1; break
	fi
	sleep 1
done
[ -n "$locked" ] || die "no 1920x1080 HDMI signal after ${LOCK_WAIT}s (source off, asleep, or not 1080p?)"
"$V4L2CTL" -d "$SD" --set-dv-bt-timings query >/dev/null

M() { "$MEDIACTL" -d "$MD" "$@"; }
M -r
M -l "\"$BRIDGE\":0->\"msm_csiphy0\":0[1]"
M -l '"msm_csiphy0":1->"msm_csid0":0[1]'
M -l '"msm_csid0":1->"msm_ispif0":0[1]'
M -l '"msm_ispif0":1->"msm_vfe0_rdi0":0[1]'
for e in "\"$BRIDGE\":0" '"msm_csiphy0":0' '"msm_csid0":0' '"msm_ispif0":0' '"msm_vfe0_rdi0":0'; do
	M -V "$e[fmt:$FMT]"
done
"$V4L2CTL" -d "$VD" --set-fmt-video=width=1920,height=1080,pixelformat=UYVY

ln -sfn "$VD" /dev/kvm-video
echo "$VD"
