#!/bin/bash
# One-command install and update of solsticekvm on an SP8096 pod that already runs Debian 12
# with the KVM kernel (README steps 1-3). Run as root from a git checkout of this repo.
#
#   sudo ./setup.sh install   # base + kvmd (made the boot default) + health + the extras listed
#                             # in /etc/solsticekvm/solsticekvm.conf; safe to run again
#   sudo ./setup.sh update    # git pull, then reinstall what changed; if kvmd does not come back,
#                             # restore the previous kvmd and checkout and say so
#   sudo ./setup.sh status
#
# Needs internet (Debian, PyPI, GitHub) and about 1.2 GB free at /opt/kvmd
# (see kvmd/README.md "Space for /opt/kvmd"). Switching the USB gadget always takes a reboot.
set -euo pipefail
REPO=$(cd "$(dirname "$0")" && pwd)
CONF=/etc/solsticekvm/solsticekvm.conf
STATE=/etc/solsticekvm/setup-state
say() { echo; echo "=== $*"; }
die() { echo "error: $*" >&2; exit 1; }
conf() { [ -r $CONF ] && sed -n "s/^$1=\"\{0,1\}\([^\"#]*[^\" #]\)\"\{0,1\}.*/\1/p" $CONF | tail -1 || true; }
[ "$(id -u)" = 0 ] || die "run as root (sudo)"

# Hash of everything that goes into the kvmd install, so update rebuilds it only when needed.
kvmd_hash() { cat "$REPO"/kvmd/kvmd-trial.sh "$REPO"/kvmd/*.patch "$REPO"/kvmd/main.yaml "$REPO"/kvmd/pod-*.sh "$REPO"/kvmd/units/* \
	"$REPO"/kvmd/tmpfiles.conf "$REPO"/kvmd/*.rules | sha256sum | cut -c1-16; }
base_hash() { cat "$REPO"/install/*.sh "$REPO"/install/units/* "$REPO"/gadget/* "$REPO"/capture/hdmi-setup.sh \
	"$REPO"/web/index.html "$REPO"/web/kvm-hid.c | sha256sum | cut -c1-16; }
state() { [ -r $STATE ] && sed -n "s/^$1=//p" $STATE | tail -1 || true; }
save_state() {
	install -d -m 755 /etc/solsticekvm
	printf 'rev=%s\nkvmd=%s\nbase=%s\n' "$(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo none)" \
		"$(kvmd_hash)" "$(base_hash)" > $STATE
}

preflight() {
	[ "$(uname -m)" = aarch64 ] || die "not an aarch64 system"
	modinfo tc358840 >/dev/null 2>&1 || die "no tc358840 module: install the KVM kernel first (README step 3)"
	[ -n "$(ls /sys/class/udc 2>/dev/null)" ] || die "no USB device controller: KVM kernel missing?"
	grep -qs 'bookworm' /etc/os-release || echo "warning: tested on Debian 12 (bookworm) only"
	if [ ! -x /opt/kvmd/venv/bin/kvmd ]; then
		mkdir -p /opt/kvmd
		free=$(df -Pm /opt/kvmd | awk 'NR==2 {print $4}')
		[ "$free" -ge 1200 ] || die "only ${free} MB free at /opt/kvmd, need 1200: mount the spare userdata partition there (kvmd/README.md)"
	fi
}

site_conf() {
	if [ ! -e $CONF ]; then
		install -d -m 755 /etc/solsticekvm
		install -m 600 "$REPO/install/solsticekvm.conf.example" $CONF
		echo "wrote $CONF: edit it (target name/MAC, ntfy, EXTRAS) and run this again to add extras"
	fi
}

extras() {
	local list; list=$(conf EXTRAS)
	[ -n "$(conf TARGET_MAC)" ] && "$REPO/kvmd/kvmd-extras.sh" wol
	for e in $list; do
		case "$e" in
		ocr|vnc|powerkey|nbd|metrics) "$REPO/kvmd/kvmd-extras.sh" "$e" ;;
		watch) "$REPO/kvmd/kvmd-extras.sh" ocr; "$REPO/watch/watch.sh" install; "$REPO/watch/watch.sh" schedule ;;
		*) echo "warning: unknown EXTRAS entry: $e" ;;
		esac
	done
}

kvmd_healthy() {  # kvmd answers its API (root may use the UNIX socket without a password)
	for _ in $(seq 30); do
		curl -s --max-time 3 --unix-socket /run/kvmd/kvmd.sock http://localhost/info 2>/dev/null \
			| grep -q '"ok": *true' && return 0
		sleep 2
	done
	return 1
}

do_install() {
	preflight
	site_conf
	say "Network: fixed MAC for the wired NIC"
	[ -e /etc/systemd/network/10-solsticekvm-pin-mac.link ] || sh "$REPO/install/pin-mac.sh"
	say "SolsticeKVM base (native build; also the fallback page)"
	if [ -e /etc/kvmd/default ]; then "$REPO/install/build-native.sh"; else "$REPO/install/build-native.sh" --start; fi
	say "kvmd"
	"$REPO/kvmd/kvmd-trial.sh" install
	first_default=""
	[ -e /etc/kvmd/default ] || first_default=1
	"$REPO/kvmd/kvmd-trial.sh" default
	say "Pod health"
	"$REPO/health/health.sh" install
	say "Extras from $CONF"
	extras
	save_state
	say "Done"
	if [ -n "$first_default" ]; then
		echo "Reboot now (sudo reboot) to switch the USB gadget to kvmd. Then open https://$(hostname -I | awk '{print $1}')/"
	fi
	echo "kvmd login: admin, password in /root/kvmd-admin-password (change: sudo kvmd-htpasswd set admin; see docs/LOGIN.md)"
}

do_update() {
	[ -d "$REPO/.git" ] || die "$REPO is not a git checkout"
	preflight
	old_rev=$(git -C "$REPO" rev-parse HEAD)
	say "git pull"
	git -C "$REPO" pull --ff-only
	new_rev=$(git -C "$REPO" rev-parse HEAD)
	[ "$old_rev" != "$new_rev" ] || [ "$(state kvmd)" != "$(kvmd_hash)" ] || [ "$(state base)" != "$(base_hash)" ] \
		|| { echo "already up to date"; exit 0; }

	if [ "$(state base)" != "$(base_hash)" ]; then
		say "SolsticeKVM base changed: rebuilding"
		"$REPO/install/build-native.sh"
	fi
	if [ "$(state kvmd)" != "$(kvmd_hash)" ]; then
		say "kvmd changed: saving the current install for rollback"
		rm -rf /opt/kvmd/rollback; mkdir -p /opt/kvmd/rollback
		cp -a /opt/kvmd/venv /opt/kvmd/bin /opt/kvmd/rollback/
		cp -a /etc/kvmd /opt/kvmd/rollback/etc-kvmd
		cp -a /etc/systemd/system/kvmd*.service /opt/kvmd/rollback/ 2>/dev/null || true
		if ! "$REPO/kvmd/kvmd-trial.sh" install || ! { [ ! -e /etc/kvmd/default ] || "$REPO/kvmd/kvmd-trial.sh" default; }; then
			rollback "$old_rev"
		fi
		if systemctl -q is-active kvmd.service; then
			systemctl restart kvmd.service; systemctl start kvmd-nginx.service
			kvmd_healthy || rollback "$old_rev"
		fi
	fi
	say "Health and extras"
	"$REPO/health/health.sh" install
	extras
	save_state
	echo "updated $old_rev -> $new_rev"
	echo "Changes to the USB gadget (kvmd-otg, gadget scripts) take effect at the next reboot."
}

rollback() {
	echo "!!! kvmd did not come back: restoring the previous install" >&2
	rm -rf /opt/kvmd/venv /opt/kvmd/bin
	cp -a /opt/kvmd/rollback/venv /opt/kvmd/rollback/bin /opt/kvmd/
	rm -rf /etc/kvmd; cp -a /opt/kvmd/rollback/etc-kvmd /etc/kvmd
	cp -a /opt/kvmd/rollback/kvmd*.service /etc/systemd/system/ 2>/dev/null || true
	systemctl daemon-reload
	if systemctl -q is-enabled kvmd.service 2>/dev/null; then
		systemctl restart kvmd.service; systemctl start kvmd-nginx.service
	fi
	git -C "$REPO" checkout -q "$1"
	die "update rolled back to $1 (the checkout is now detached there; 'git -C $REPO checkout -' returns to the branch)"
}

do_status() {
	echo "checkout: $(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo '?')  installed: $(state rev | cut -c1-7)"
	"$REPO/kvmd/kvmd-trial.sh" status || true
	systemctl --no-pager --lines=0 status solsticekvm-watch kvmd-vnc 2>/dev/null | grep -E '^\S|Active:' || true
	[ -x /usr/local/lib/solsticekvm/capture-health.sh ] && /bin/bash /usr/local/lib/solsticekvm/capture-health.sh --status || true
	echo "SoC max temp: $(( $(cat /sys/class/thermal/thermal_zone*/temp | sort -n | tail -1) / 1000 )) C"
}

case "${1:-}" in
install) do_install ;;
update) do_update ;;
status) do_status ;;
*) sed -n 2,14p "$0"; exit 2 ;;
esac
