#!/bin/sh
# Pod health pieces: persistent journal, hardware watchdog, reboot on panic,
# capture health check. Run as root from the repo.
#   sudo ./health/health.sh install     # watchdog and journal take full effect after a reboot
#   sudo ./health/health.sh status
#   sudo ./health/health.sh uninstall   # journal files already written stay in /var/log/journal
set -eu
H=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
L=/usr/local/lib/solsticekvm U=/etc/systemd/system
case "${1:-}" in
install)
	[ -x $L/v4l2-ctl ] || { echo "SolsticeKVM is not installed (install/install.sh)" >&2; exit 1; }
	ls /dev/watchdog0 >/dev/null 2>&1 || echo "warning: no /dev/watchdog0, the watchdog setting will do nothing"
	install -D -m 644 "$H/journald-solsticekvm.conf" /etc/systemd/journald.conf.d/solsticekvm.conf
	install -D -m 644 "$H/watchdog.conf" /etc/systemd/system.conf.d/solsticekvm-watchdog.conf
	install -D -m 644 "$H/sysctl-solsticekvm.conf" /etc/sysctl.d/90-solsticekvm.conf
	install -m 644 "$H/capture-health.sh" $L/
	install -m 644 "$H"/units/solsticekvm-capture-health.* $U/
	mkdir -p /var/log/journal
	systemd-tmpfiles --create --prefix /var/log/journal
	sysctl -q -p /etc/sysctl.d/90-solsticekvm.conf
	systemctl daemon-reload
	systemctl restart systemd-journald
	systemctl enable --now solsticekvm-capture-health.timer
	echo "Installed. Reboot once to arm the watchdog."
	;;
status)
	systemctl show -p RuntimeWatchdogUSec -p RebootWatchdogUSec
	journalctl -b -u init.scope --no-pager -g 'hardware watchdog' | tail -1
	sysctl kernel.panic
	journalctl --disk-usage; journalctl -b -1 -n 1 --no-pager -q || echo 'no previous boot in the journal'
	systemctl --no-pager list-timers solsticekvm-capture-health.timer | head -2
	/bin/bash $L/capture-health.sh --status
	;;
uninstall)
	systemctl disable --now solsticekvm-capture-health.timer 2>/dev/null || true
	rm -f $U/solsticekvm-capture-health.service $U/solsticekvm-capture-health.timer $L/capture-health.sh
	rm -f /etc/systemd/journald.conf.d/solsticekvm.conf /etc/systemd/system.conf.d/solsticekvm-watchdog.conf \
		/etc/sysctl.d/90-solsticekvm.conf
	systemctl daemon-reload
	systemctl restart systemd-journald
	echo "Removed. Reboot to disarm the watchdog; kernel.panic returns to default at reboot."
	;;
*) echo "usage: $0 install|status|uninstall" >&2; exit 2 ;;
esac
