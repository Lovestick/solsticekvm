#!/bin/bash
# Optional kvmd features for the pod, on top of kvmd-trial.sh install.
#
#   sudo ./kvmd/kvmd-extras.sh ocr          # text recognition (select text on screen, screen-watch): libtesseract + English
#   sudo ./kvmd/kvmd-extras.sh vnc          # VNC server on port 5900 (log in with a kvmd user; client needs VeNCrypt, e.g. TigerVNC)
#   sudo ./kvmd/kvmd-extras.sh wol [MAC [BROADCAST [NAME]]]  # Wake-on-LAN button in the kvmd GPIO menu;
#                                    # without arguments, TARGET_MAC/BROADCAST/NAME from the config below
#   sudo ./kvmd/kvmd-extras.sh remove ocr|vnc|wol
#
# Site settings: /etc/solsticekvm/solsticekvm.conf (template: install/solsticekvm.conf.example).
# The WoL MAC and address live only on the pod, never in this repo.
# Each step restarts kvmd (a few seconds without video and keys); the USB gadget is untouched.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
O=/etc/kvmd/override.d
CONF=/etc/solsticekvm/solsticekvm.conf
conf() { [ -r $CONF ] && sed -n "s/^$1=\([^ #]*\).*/\1/p" $CONF | tail -1 || true; }
die() { echo "error: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root"
[ -x /opt/kvmd/venv/bin/kvmd ] || die "kvmd is not installed (kvmd-trial.sh install)"

restart_kvmd() {
	/opt/kvmd/venv/bin/kvmd -m >/dev/null || die "kvmd config check failed"
	# kvmd-nginx Requires= kvmd, so restart both (restart also restarts units that require kvmd).
	systemctl restart kvmd.service
	systemctl start kvmd-nginx.service
}

case "${1:-}" in
ocr)
	free_root=$(df -Pm / | awk 'NR==2 {print $4}')
	[ "$free_root" -ge 200 ] || die "only ${free_root} MB free on /, want 200"
	DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends libtesseract5 tesseract-ocr-eng
	apt-get clean
	td=$(dirname "$(dpkg -L tesseract-ocr-eng | grep '/eng.traineddata$' | head -1)")
	[ -n "$td" ] || die "eng.traineddata not found"
	printf 'kvmd:\n    ocr:\n        tessdata: %s\n' "$td" > $O/60-solsticekvm-ocr.yaml
	restart_kvmd
	echo "OCR on (tessdata $td). / free: $(df -Pm / | awk 'NR==2 {print $4}') MB"
	;;
vnc)
	getent group kvmd-vnc >/dev/null || groupadd --system kvmd-vnc
	id -u kvmd-vnc >/dev/null 2>&1 || useradd --system --no-create-home --home-dir /nonexistent \
		--shell /usr/sbin/nologin -g kvmd-vnc kvmd-vnc
	usermod -aG kvmd kvmd-vnc
	install -d -m 755 /etc/kvmd/vnc/ssl
	if [ ! -s /etc/kvmd/vnc/ssl/server.crt ]; then
		openssl req -x509 -nodes -newkey rsa:2048 -days 3650 -subj "/CN=$(hostname)" \
			-keyout /etc/kvmd/vnc/ssl/server.key -out /etc/kvmd/vnc/ssl/server.crt 2>/dev/null
		chgrp kvmd-vnc /etc/kvmd/vnc/ssl/server.key
		chmod 640 /etc/kvmd/vnc/ssl/server.key
	fi
	install -m 644 "$REPO/kvmd/units/kvmd-vnc.service" /etc/systemd/system/
	systemctl daemon-reload
	/opt/kvmd/venv/bin/kvmd -m >/dev/null || die "kvmd config check failed"
	systemctl enable --now kvmd-vnc.service
	echo "VNC on port 5900: log in with a kvmd user (admin). Use a VeNCrypt client such as TigerVNC."
	;;
wol)
	mac=${2:-$(conf TARGET_MAC)}
	ip=${3:-$(conf TARGET_BROADCAST)}; ip=${ip:-255.255.255.255}
	name=${4:-$(conf TARGET_NAME)}; name=${name:-Server}
	[ -n "$mac" ] || die "no MAC: give one, or set TARGET_MAC in $CONF"
	echo "$mac" | grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || die "bad MAC: $mac"
	cat > $O/70-solsticekvm-wol.yaml <<YAML
# Wake-on-LAN for the KVM target. Written by kvmd-extras.sh; local to this pod.
kvmd:
    gpio:
        drivers:
            wol_target:
                type: wol
                mac: "$mac"
                ip: "$ip"
        scheme:
            wol_target:
                driver: wol_target
                pin: 0
                mode: output
                switch: false
        view:
            header:
                title: Power
            table:
                - ["#$name", "wol_target|confirm|Wake-on-LAN"]
YAML
	restart_kvmd
	echo "WoL button added (GPIO menu: Power)."
	;;
remove)
	case "${2:-}" in
	ocr) rm -f $O/60-solsticekvm-ocr.yaml; restart_kvmd
	     echo "OCR config removed (packages kept: apt-get purge libtesseract5 tesseract-ocr-eng to drop them)" ;;
	vnc) systemctl disable --now kvmd-vnc.service 2>/dev/null || true
	     rm -f /etc/systemd/system/kvmd-vnc.service; systemctl daemon-reload; echo "VNC removed" ;;
	wol) rm -f $O/70-solsticekvm-wol.yaml; restart_kvmd; echo "WoL button removed" ;;
	*) die "remove ocr|vnc|wol" ;;
	esac
	;;
*) sed -n 2,13p "$0"; exit 2 ;;
esac
