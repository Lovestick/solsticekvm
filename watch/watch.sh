#!/bin/sh
# Crash watcher for the KVM target. Needs kvmd (kvmd-trial.sh) and OCR (kvmd-extras.sh ocr).
#   sudo ./watch/watch.sh install     # installs and starts; then set NTFY_URL in /etc/solsticekvm/solsticekvm.conf
#   sudo ./watch/watch.sh test        # one screen check (prints OCR text) and a test notification
#   sudo ./watch/watch.sh uninstall   # keeps /etc/solsticekvm/solsticekvm.conf
set -eu
W=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
L=/usr/local/lib/solsticekvm
case "${1:-}" in
install)
	[ -x /opt/kvmd/venv/bin/python3 ] || { echo "kvmd is not installed" >&2; exit 1; }
	install -d $L /etc/solsticekvm
	install -m 644 "$W/screen-watch.py" $L/
	install -m 644 "$W/solsticekvm-watch.service" /etc/systemd/system/
	if [ ! -e /etc/solsticekvm/solsticekvm.conf ]; then
		install -m 600 "$W/../install/solsticekvm.conf.example" /etc/solsticekvm/solsticekvm.conf
		echo "wrote /etc/solsticekvm/solsticekvm.conf: set NTFY_URL, then systemctl restart solsticekvm-watch"
	fi
	systemctl daemon-reload
	systemctl enable --now solsticekvm-watch.service
	;;
test)
	/opt/kvmd/venv/bin/python3 $L/screen-watch.py --once
	/opt/kvmd/venv/bin/python3 $L/screen-watch.py --test
	;;
uninstall)
	systemctl disable --now solsticekvm-watch.service 2>/dev/null || true
	rm -f /etc/systemd/system/solsticekvm-watch.service $L/screen-watch.py
	systemctl daemon-reload
	echo "removed (kept /etc/solsticekvm/solsticekvm.conf)"
	;;
*) sed -n 2,5p "$0"; exit 2 ;;
esac
