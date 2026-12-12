#!/bin/sh
# Install SolsticeKVM on the pod's Debian from a bundle made by make-bundle.sh.
# Run as root from the unpacked bundle:  sh install.sh [--start]
# Everything goes under /usr/local/lib/solsticekvm, /usr/local/share/solsticekvm,
# /etc/solsticekvm and four units in /etc/systemd/system. No packages are installed and no
# existing file is changed. uninstall.sh removes it all again (it keeps the token unless --purge).
set -eu
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
sha256sum -c --quiet SHA256SUMS || { echo "bundle checksum mismatch" >&2; exit 1; }
L=/usr/local/lib/solsticekvm S=/usr/local/share/solsticekvm U=/etc/systemd/system

for u in units/*.service; do
	t=$U/$(basename "$u")
	[ ! -e "$t" ] || cmp -s "$u" "$t" || grep -q '^Description=SolsticeKVM' "$t" ||
		{ echo "refusing: $t exists and is not ours" >&2; exit 1; }
done
install -d -m 755 $L $L/lib $S $S/web
install -m 755 bin/ustreamer bin/kvm-hid bin/v4l2-ctl bin/media-ctl $L/
install -m 644 kvm-gadget.sh hdmi-setup.sh uninstall.sh $L/
cp -P lib/* $L/lib/
install -m 644 web/index.html $S/web/
install -m 644 edid-1080p60.bin $S/
install -m 644 units/*.service $U/
install -d -m 700 /etc/solsticekvm
if [ ! -s /etc/solsticekvm/token ]; then
	(umask 077; head -c 18 /dev/urandom | base64 | tr '+/' 'xy' > /etc/solsticekvm/token)
	echo "new access code written to /etc/solsticekvm/token"
fi
systemctl daemon-reload
systemctl enable solsticekvm-gadget.service solsticekvm-capture.service \
	solsticekvm-stream.service solsticekvm-web.service
if [ "${1:-}" = --start ]; then
	systemctl start solsticekvm-gadget.service solsticekvm-web.service
	systemctl start --no-block solsticekvm-capture.service solsticekvm-stream.service
fi
echo "installed; page: http://<pod>:8081/#token=<contents of /etc/solsticekvm/token>"
