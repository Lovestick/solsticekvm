#!/bin/sh
# Collect the built pieces into solsticekvm-bundle/ (+ .tar.gz) for install.sh.
#   make-bundle.sh REPO USTREAMER KVM_HID V4L2CTL MEDIACTL LIBDIR... EDID
# USTREAMER/KVM_HID are the aarch64 builds (capture/STREAMING.md, web/README.md); V4L2CTL,
# MEDIACTL and the LIBDIRs come from the checksum-verified Debian bookworm arm64 debs.
set -eu
R=$1 US=$2 KH=$3 V4=$4 MC=$5; shift 5
B=solsticekvm-bundle; rm -rf $B; mkdir -p $B/bin $B/lib $B/web $B/units
cp "$US" $B/bin/ustreamer; cp "$KH" $B/bin/kvm-hid; cp "$V4" $B/bin/v4l2-ctl; cp "$MC" $B/bin/media-ctl
while [ $# -gt 1 ]; do
	for f in "$1"/*; do [ -e "$B/lib/${f##*/}" ] || [ -L "$B/lib/${f##*/}" ] || cp -P "$f" $B/lib/; done
	shift
done
# libevent_pthreads needs libevent_core-2.1.so.7; Debian's libevent-2.1.so.7 holds the same code.
[ -e $B/lib/libevent_core-2.1.so.7 ] || ln -s libevent-2.1.so.7 $B/lib/libevent_core-2.1.so.7
cp "$1" $B/edid-1080p60.bin
cp "$R/gadget/kvm-gadget.sh" "$R/capture/hdmi-setup.sh" "$R/install/install.sh" "$R/install/uninstall.sh" $B/
cp "$R/web/index.html" $B/web/; cp "$R"/install/units/*.service $B/units/
(cd $B && find . -type f ! -name SHA256SUMS | sort | xargs sha256sum > SHA256SUMS)
tar czf $B.tar.gz $B; echo "$B.tar.gz: $(sha256sum < $B.tar.gz | cut -c1-16)"
