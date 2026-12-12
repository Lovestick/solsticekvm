#!/bin/sh
# Crash watcher for the KVM target. Needs kvmd (kvmd-trial.sh) and OCR (kvmd-extras.sh ocr).
#   sudo ./watch/watch.sh install     # installs and starts; then set NTFY_URL in /etc/solsticekvm/solsticekvm.conf
#   sudo ./watch/watch.sh test        # one screen check (prints OCR text) and a test notification
#   sudo ./watch/watch.sh schedule    # (re)create timers from SCHEDULE_WAKE / SCHEDULE_POWERKEY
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
	install -m 755 "$W/kvm-action.sh" $L/
	install -m 644 "$W/solsticekvm-watch.service" /etc/systemd/system/
	if [ ! -e /etc/solsticekvm/solsticekvm.conf ]; then
		install -m 600 "$W/../install/solsticekvm.conf.example" /etc/solsticekvm/solsticekvm.conf
		echo "wrote /etc/solsticekvm/solsticekvm.conf: set NTFY_URL, then systemctl restart solsticekvm-watch"
	fi
	systemctl daemon-reload
	systemctl enable solsticekvm-watch.service
	systemctl restart solsticekvm-watch.service   # pick up new code on a re-install
	;;
test)
	/opt/kvmd/venv/bin/python3 $L/screen-watch.py --once
	/opt/kvmd/venv/bin/python3 $L/screen-watch.py --test
	;;
schedule)
	C=/etc/solsticekvm/solsticekvm.conf
	[ -x $L/kvm-action.sh ] || install -m 755 "$W/kvm-action.sh" $L/
	for a in wake powerkey; do
		key=SCHEDULE_$(echo $a | tr a-z A-Z)
		when=$( [ -r $C ] && sed -n "s/^$key=\"\{0,1\}\([^\"#]*[^\" #]\)\"\{0,1\}.*/\1/p" $C | tail -1 || true)
		u=/etc/systemd/system/solsticekvm-$a
		if [ -z "$when" ]; then
			systemctl disable --now solsticekvm-$a.timer 2>/dev/null || true
			rm -f $u.timer $u.service
			continue
		fi
		systemd-analyze calendar "$when" >/dev/null || { echo "bad $key: $when" >&2; exit 1; }
		printf '[Unit]\nDescription=SolsticeKVM: scheduled %s\nAfter=kvmd.service\n\n[Service]\nType=oneshot\nExecStart=%s/kvm-action.sh %s\n' "$a" "$L" "$a" > $u.service
		# Persistent=false: a shutdown missed while the pod was off is never sent late.
		printf '[Unit]\nDescription=SolsticeKVM: %s on schedule\n\n[Timer]\nOnCalendar=%s\nPersistent=false\n\n[Install]\nWantedBy=timers.target\n' "$a" "$when" > $u.timer
		systemctl daemon-reload
		systemctl enable --now solsticekvm-$a.timer
		echo "$a: $when"
	done
	systemctl daemon-reload
	systemctl --no-pager list-timers 'solsticekvm-wake.timer' 'solsticekvm-powerkey.timer' 2>/dev/null | head -4
	;;
uninstall)
	for a in wake powerkey; do
		systemctl disable --now solsticekvm-$a.timer 2>/dev/null || true
		rm -f /etc/systemd/system/solsticekvm-$a.timer /etc/systemd/system/solsticekvm-$a.service
	done
	systemctl disable --now solsticekvm-watch.service 2>/dev/null || true
	rm -f /etc/systemd/system/solsticekvm-watch.service $L/screen-watch.py $L/kvm-action.sh
	systemctl daemon-reload
	echo "removed (kept /etc/solsticekvm/solsticekvm.conf)"
	;;
*) sed -n 2,6p "$0"; exit 2 ;;
esac
