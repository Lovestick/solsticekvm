#!/bin/sh
# Remove SolsticeKVM installed by install.sh.  sh uninstall.sh [--purge]  (--purge also drops the token)
set -eu
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
for u in web stream capture gadget; do
	systemctl disable --now solsticekvm-$u.service 2>/dev/null || true
	rm -f /etc/systemd/system/solsticekvm-$u.service
done
systemctl daemon-reload
rm -rf /usr/local/lib/solsticekvm /usr/local/share/solsticekvm
[ "${1:-}" != --purge ] || rm -rf /etc/solsticekvm
echo "SolsticeKVM removed"
