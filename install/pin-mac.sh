#!/bin/sh
# Give the pod's wired NIC a fixed MAC address. The SP8096's NIC has no burned-in MAC
# that Linux reads, so the driver picks a random one and DHCP may hand out a new IP.
# Pins the MAC the interface has now (so the current DHCP lease and any reservation
# stay valid) with a systemd .link file, applied by udev at every boot.
#   sudo sh install/pin-mac.sh [IFACE] [MAC]   # default: the interface of the default route, its current MAC
#   sudo sh install/pin-mac.sh --remove
set -eu
F=/etc/systemd/network/10-solsticekvm-pin-mac.link
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
if [ "${1:-}" = --remove ]; then
	rm -f "$F"; echo "removed $F (takes effect at the next boot)"; exit 0
fi
ifc=${1:-$(ip -4 route show default | awk '{print $5; exit}')}
[ -n "$ifc" ] && [ -e "/sys/class/net/$ifc" ] || { echo "no such interface: ${ifc:-?}" >&2; exit 1; }
mac=${2:-$(cat "/sys/class/net/$ifc/address")}
echo "$mac" | grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || { echo "bad MAC: $mac" >&2; exit 1; }
path=$(udevadm info -q property -p "/sys/class/net/$ifc" | sed -n 's/^ID_PATH=//p')
[ -n "$path" ] || { echo "no ID_PATH for $ifc; cannot match it reliably" >&2; exit 1; }
mkdir -p /etc/systemd/network
cat > "$F" <<LINK
# Written by solsticekvm install/pin-mac.sh: fixed MAC for the wired NIC.
[Match]
Path=$path

[Link]
NamePolicy=keep kernel database onboard slot path
AlternativeNamesPolicy=database onboard slot path
MACAddressPolicy=none
MACAddress=$mac
LINK
echo "pinned $ifc ($path) to $mac from the next boot: $F"
# A NetworkManager profile with its own cloned MAC would override this; show any.
if command -v nmcli >/dev/null 2>&1; then
	nmcli -g UUID,TYPE connection show 2>/dev/null | while IFS=: read -r uuid type; do
		[ "$type" = 802-3-ethernet ] || continue
		c=$(nmcli -g connection.id,802-3-ethernet.cloned-mac-address connection show "$uuid" 2>/dev/null | tr '\n' ' ')
		case "$c" in *:*:*) echo "NetworkManager profile with its own MAC setting: $c" ;; esac
	done
fi
