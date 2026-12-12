#!/bin/sh
# Remove SolsticeKVM installed by install.sh.  sh uninstall.sh [--purge]  (--purge also drops the token)
set -eu
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
for u in web stream capture; do
	systemctl disable --now solsticekvm-$u.service 2>/dev/null || true
done
# The gadget is not stopped: changing it at runtime hung the pod's kernel. It goes away at
# the next reboot. The unit has no ExecStop, so nothing runs at shutdown.
systemctl disable solsticekvm-gadget.service 2>/dev/null || true
for u in web stream capture gadget; do rm -f /etc/systemd/system/solsticekvm-$u.service; done
systemctl daemon-reload
rm -rf /usr/local/lib/solsticekvm /usr/local/share/solsticekvm
[ "${1:-}" != --purge ] || rm -rf /etc/solsticekvm
echo "SolsticeKVM removed (the USB gadget stays until the next reboot)"
