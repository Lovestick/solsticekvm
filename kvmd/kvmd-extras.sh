#!/bin/bash
# Optional kvmd features for the pod, on top of kvmd-trial.sh install.
#
#   sudo ./kvmd/kvmd-extras.sh ocr          # text recognition (select text on screen, screen-watch): libtesseract + English
#   sudo ./kvmd/kvmd-extras.sh vnc          # VNC server on port 5900 (log in with a kvmd user; client needs VeNCrypt, e.g. TigerVNC)
#   sudo ./kvmd/kvmd-extras.sh wol [MAC [BROADCAST [NAME]]]  # Wake-on-LAN button in the kvmd GPIO menu;
#                                    # without arguments, TARGET_MAC/BROADCAST/NAME from the config below
#   sudo ./kvmd/kvmd-extras.sh powerkey     # "Power key" button: sends the USB keyboard Power key, which most
#                                    # OSes treat as a clean shutdown request (like a short power-button press)
#   sudo ./kvmd/kvmd-extras.sh nbd          # virtual media from the network: boot an ISO straight from an
#                                    # http(s):// or sftp:// URL (kvmd's Drive menu), no copy on the pod
#   sudo ./kvmd/kvmd-extras.sh metrics      # Prometheus metrics at https://<pod>/api/export/prometheus/metrics
#                                    # without a login (read-only: temperatures, HID/video/drive state)
#   sudo ./kvmd/kvmd-extras.sh config       # re-apply the repo's kvmd platform config (main.yaml) to an install
#   sudo ./kvmd/kvmd-extras.sh totp         # two-factor login (run it yourself over SSH: it shows a QR code)
#   sudo ./kvmd/kvmd-extras.sh remove ocr|vnc|wol|powerkey|totp
#
# Site settings: /etc/solsticekvm/solsticekvm.conf (template: install/solsticekvm.conf.example).
# The WoL MAC and address live only on the pod, never in this repo.
# Each step restarts kvmd (a few seconds without video and keys); the USB gadget is untouched.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
O=/etc/kvmd/override.d
CONF=/etc/solsticekvm/solsticekvm.conf
conf() { [ -r $CONF ] && sed -n "s/^$1=\([^ #]*\).*/\1/p" $CONF | tail -1 || true; }
L=/usr/local/lib/solsticekvm
die() { echo "error: $*" >&2; exit 1; }
set_conf() {  # KEY VALUE: update or add a line in the site config
	install -d -m 755 /etc/solsticekvm
	[ -e $CONF ] || install -m 600 "$REPO/install/solsticekvm.conf.example" $CONF
	if grep -q "^$1=" $CONF; then sed -i "s|^$1=[^ #]*|$1=$2|" $CONF; else echo "$1=$2" >> $CONF; fi
}

# The Power menu in kvmd's GPIO panel: Wake-on-LAN (if TARGET_MAC is set) and the Power key
# button (if powerkey is installed). One file, because kvmd replaces lists when merging overrides.
write_power_menu() {
	f=$O/70-solsticekvm-power.yaml
	rm -f $O/70-solsticekvm-wol.yaml   # older single-button file
	mac=$(conf TARGET_MAC); ip=$(conf TARGET_BROADCAST); name=$(conf TARGET_NAME)
	ip=${ip:-255.255.255.255}; name=${name:-Server}
	key=""; [ -x $L/send-power-key.sh ] && key=1
	if [ -z "$mac" ] && [ -z "$key" ]; then rm -f $f; return; fi
	[ -z "$mac" ] || echo "$mac" | grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || die "bad MAC: $mac"
	{
		echo "# Power menu for the KVM target. Written by kvmd-extras.sh from $CONF; local to this pod."
		echo "kvmd:"
		echo "    gpio:"
		echo "        drivers:"
		[ -z "$mac" ] || printf '            wol_target:\n                type: wol\n                mac: "%s"\n                ip: "%s"\n' "$mac" "$ip"
		[ -z "$key" ] || printf '            power_key:\n                type: cmd\n                cmd: [%s]\n' "$L/send-power-key.sh"
		echo "        scheme:"
		[ -z "$mac" ] || printf '            wol_target:\n                driver: wol_target\n                pin: 0\n                mode: output\n                switch: false\n'
		[ -z "$key" ] || printf '            power_key:\n                driver: power_key\n                pin: 0\n                mode: output\n                switch: false\n'
		printf '        view:\n            header:\n                title: Power\n            table:\n'
		[ -z "$mac" ] || printf '                - ["#%s", "wol_target|confirm|Wake-on-LAN"]\n' "$name"
		[ -z "$key" ] || printf '                - ["#%s", "power_key|confirm|Power key (clean shutdown)"]\n' "$name"
	} > $f
}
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
	[ -z "${2:-}" ] || set_conf TARGET_MAC "$2"
	[ -z "${3:-}" ] || set_conf TARGET_BROADCAST "$3"
	[ -z "${4:-}" ] || set_conf TARGET_NAME "$4"
	[ -n "$(conf TARGET_MAC)" ] || die "no MAC: give one, or set TARGET_MAC in $CONF"
	write_power_menu
	restart_kvmd
	echo "WoL button added (GPIO menu: Power)."
	;;
powerkey)
	install -m 755 "$REPO/kvmd/send-power-key.sh" $L/send-power-key.sh
	write_power_menu
	restart_kvmd
	echo "Power key button added (GPIO menu: Power, asks for confirmation)."
	;;
nbd)
	modinfo nbd >/dev/null 2>&1 || die "this kernel has no nbd module (CONFIG_BLK_DEV_NBD)"
	# No nfs://: kvmd's libnfs binding needs libnfs 6, Debian bookworm has 4 (the patch leaves NFS out).
	VIRTUAL_ENV=/opt/kvmd/venv /opt/kvmd/bootstrap/bin/uv pip install -q paramiko   # sftp://
	site=$(/opt/kvmd/venv/bin/python -c 'import kvmd, os; print(os.path.dirname(os.path.dirname(kvmd.__file__)))')
	c="$site/kvmd/nbd/controller.py"
	if ! grep -q 'NFS (libnfs >= 6)' "$c"; then
		grep -q 'solsticekvm: SMB' "$c" && die "$c has an older solsticekvm patch; reinstall kvmd (kvmd-trial.sh install), then run this again"
		(cd "$site" && git apply -p1 "$REPO/kvmd/kvmd-nbd-optional-remotes.patch")
	fi
	# kvmd-nbd waits on its worker with os.PIDFD_NONBLOCK, which kvmd's Python lacks.
	grep -q 'solsticekvm: the uv-managed Python' "$site/kvmd/aiomulti.py" \
		|| (cd "$site" && git apply -p1 "$REPO/kvmd/kvmd-pidfd-nonblock.patch")
	echo "options nbd nbds_max=16" > /etc/modprobe.d/solsticekvm-nbd.conf
	echo nbd > /etc/modules-load.d/solsticekvm-nbd.conf
	if [ -e /sys/module/nbd ] && [ ! -e /sys/block/nbd15 ]; then
		modprobe -r nbd || die "nbd is loaded with fewer than 16 devices and busy; reboot, then run this again"
	fi
	modprobe nbd nbds_max=16
	getent group kvmd-nbd >/dev/null || groupadd --system kvmd-nbd
	id -u kvmd-nbd >/dev/null 2>&1 || useradd --system --no-create-home --home-dir /nonexistent \
		--shell /usr/sbin/nologin -g kvmd-nbd kvmd-nbd
	usermod -aG kvmd kvmd-nbd
	usermod -aG kvmd-nbd kvmd
	install -m 644 "$REPO/kvmd/98-kvmd-nbd.rules" /etc/udev/rules.d/
	udevadm control --reload
	udevadm trigger --action=add /sys/block/nbd15
	install -m 644 "$REPO/kvmd/units/kvmd-nbd.service" /etc/systemd/system/
	systemctl daemon-reload
	systemctl enable --now kvmd-nbd.service
	restart_kvmd
	echo "Network media on: in kvmd's Drive menu, give an http(s):// or sftp:// URL to an ISO or image."
	echo "An http server must answer Range requests with 206 (python3 -m http.server does not)."
	;;
metrics)
	printf 'kvmd:\n    prometheus:\n        auth:\n            enabled: false\n' > $O/65-solsticekvm-metrics.yaml
	restart_kvmd
	echo "Metrics: https://$(hostname -I | awk '{print $1}')/api/export/prometheus/metrics (no login; scrape with insecure_skip_verify for the self-signed cert)"
	;;
config)
	install -m 644 "$REPO/kvmd/main.yaml" /usr/lib/kvmd/main.yaml
	install -m 755 "$REPO/kvmd/pod-throttled.sh" /usr/lib/kvmd/pod-throttled.sh
	restart_kvmd
	echo "kvmd platform config updated."
	;;
totp)
	[ -t 0 ] || die "run this yourself in an SSH session: it shows a QR code to scan"
	/opt/kvmd/venv/bin/kvmd-totp init
	echo "2FA on: log in with your password followed by the 6-digit code (no space), in the web UI and VNC."
	;;
remove)
	case "${2:-}" in
	ocr) rm -f $O/60-solsticekvm-ocr.yaml; restart_kvmd
	     echo "OCR config removed (packages kept: apt-get purge libtesseract5 tesseract-ocr-eng to drop them)" ;;
	vnc) systemctl disable --now kvmd-vnc.service 2>/dev/null || true
	     rm -f /etc/systemd/system/kvmd-vnc.service; systemctl daemon-reload; echo "VNC removed" ;;
	wol) set_conf TARGET_MAC ""; write_power_menu; restart_kvmd; echo "WoL button removed" ;;
	powerkey) rm -f $L/send-power-key.sh; write_power_menu; restart_kvmd; echo "Power key button removed" ;;
	totp) /opt/kvmd/venv/bin/kvmd-totp del; echo "2FA off" ;;
	nbd) systemctl disable --now kvmd-nbd.service 2>/dev/null || true
	     rm -f /etc/systemd/system/kvmd-nbd.service /etc/udev/rules.d/98-kvmd-nbd.rules \
		/etc/modprobe.d/solsticekvm-nbd.conf /etc/modules-load.d/solsticekvm-nbd.conf
	     systemctl daemon-reload; restart_kvmd; echo "network media removed (nbd module stays loaded until reboot)" ;;
	metrics) rm -f $O/65-solsticekvm-metrics.yaml; restart_kvmd; echo "metrics login required again" ;;
	*) die "remove ocr|vnc|wol|powerkey|totp|nbd|metrics" ;;
	esac
	;;
*) sed -n 2,22p "$0"; exit 2 ;;
esac
