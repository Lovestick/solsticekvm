#!/bin/sh
# Crash watcher for the KVM target. Needs kvmd (kvmd-trial.sh) and OCR (kvmd-extras.sh ocr).
#   sudo ./watch/watch.sh install     # installs and starts; edit /etc/solsticekvm/watch.conf for ntfy
#   sudo ./watch/watch.sh test        # one screen check (prints OCR text) and a test notification
#   sudo ./watch/watch.sh uninstall   # keeps watch.conf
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
	if [ ! -e /etc/solsticekvm/watch.conf ]; then
		(umask 077; sed -n '/^Config:/,/^Run with/p' "$W/screen-watch.py" | sed '1d;$d' | sed 's/^  //; s/ *(.*$//; s|^NTFY_URL=.*|NTFY_URL=|' > /etc/solsticekvm/watch.conf)
		echo "wrote /etc/solsticekvm/watch.conf: set NTFY_URL, then systemctl restart solsticekvm-watch"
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
	echo "removed (kept /etc/solsticekvm/watch.conf)"
	;;
*) sed -n 2,5p "$0"; exit 2 ;;
esac
