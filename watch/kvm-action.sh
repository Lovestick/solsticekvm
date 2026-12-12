#!/bin/sh
# Press a kvmd Power-menu button from the command line or a timer. Run as root: kvmd lets
# root in over its UNIX socket without a password (works with two-factor login too).
#   kvm-action.sh wake       # Wake-on-LAN (kvmd-extras.sh wol)
#   kvm-action.sh powerkey   # USB Power key, a clean-shutdown request (kvmd-extras.sh powerkey)
set -eu
case "${1:-}" in
wake) ch=wol_target ;;
powerkey) ch=power_key ;;
*) echo "usage: $0 wake|powerkey" >&2; exit 2 ;;
esac
out=$(curl -sS --max-time 10 --unix-socket /run/kvmd/kvmd.sock -X POST \
	"http://localhost/gpio/pulse?channel=$ch") || { echo "kvmd unreachable" >&2; exit 1; }
echo "$out" | grep -q '"ok": *true' || { echo "kvmd refused: $out" >&2; exit 1; }
logger -t solsticekvm "kvm-action: $1 sent"
echo "$1 sent"
