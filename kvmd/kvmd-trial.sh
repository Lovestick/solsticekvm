#!/bin/bash
# Run PiKVM's kvmd on the pod in place of the SolsticeKVM page, keeping the page as fallback.
#
#   sudo ./kvmd/kvmd-trial.sh install    # packages, Python 3.14 venv, kvmd, config, units (starts nothing)
#   sudo ./kvmd/kvmd-trial.sh default    # from the next boot: kvmd-otg gadget + kvmd (+ virtual media)
#   sudo ./kvmd/kvmd-trial.sh undefault  # from the next boot: the SolsticeKVM gadget and page again
#   sudo ./kvmd/kvmd-trial.sh status
#   sudo ./kvmd/kvmd-trial.sh uninstall  # undefault, then remove what install added (packages stay)
#
# Switching always takes a reboot: the USB gadget is built once at boot, because removing
# gadget functions at runtime hung the pod's kernel. After `default`, the SolsticeKVM
# gadget and page still start if kvmd's data area didn't mount.
# Needs internet on the pod (Debian mirrors, PyPI, GitHub). Run from a checkout of this repo.
set -euo pipefail

KVMD_TAG=v4.244
USTREAMER_TAG=v6.67
PY_VER=3.14
PREFIX=/opt/kvmd
REPO=$(cd "$(dirname "$0")/.." && pwd)
SOLSTICE_UNITS="solsticekvm-gadget.service solsticekvm-stream.service solsticekvm-web.service"
KVMD_UNITS="kvmd-otg.service kvmd.service kvmd-nginx.service"
EXTRA_UNITS="kvmd-fallback.service"   # started on kvmd-otg failure, never enabled
MSD_IMAGE="$PREFIX/msd.img"     # virtual media storage, a sparse ext4 file on the data area
MSD_SIZE=${MSD_SIZE:-4G}
FSTAB_TAG="# solsticekvm: kvmd virtual media"

say() { echo "== $*"; }
die() { echo "error: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root"

apt_packages=(
	git ca-certificates curl openssl sudo nginx python3-venv
	build-essential pkg-config libsystemd-dev libdbus-1-dev libglib2.0-dev
	libxkbcommon0 libjpeg62-turbo-dev libevent-dev
)

python_deps=(
	ruamel.yaml aiohttp aiofiles async-lru "passlib>=1.7.4" bcrypt pyotp qrcode
	pyserial pyserial-asyncio setproctitle psutil netifaces-plus pygments pyghmi
	python-pam pillow six pyrad zstandard mako pyusb pyudev evdev "gpiod>=2.1"
	dbus-next dbus-python systemd-python hidapi python-xlib
)

add_group() { getent group "$1" >/dev/null || groupadd --system "$1"; }
add_user() { # user group [extra groups]
	id -u "$1" >/dev/null 2>&1 || useradd --system --no-create-home --home-dir /nonexistent \
		--shell /usr/sbin/nologin -g "$2" "$1"
	[ -z "${3:-}" ] || usermod -aG "$3" "$1"
}

do_install() {
	[ -x /usr/local/lib/solsticekvm/ustreamer ] || die "SolsticeKVM is not installed (install/install.sh)"
	# $PREFIX may be its own mount (the pod uses the spare userdata partition); apt still
	# needs room on /.
	mkdir -p "$PREFIX"
	free_opt=$(df -Pm "$PREFIX" | awk 'NR==2 {print $4}')
	free_root=$(df -Pm / | awk 'NR==2 {print $4}')
	[ "$free_opt" -ge 1200 ] || die "need about 1.2 GB free for $PREFIX, have ${free_opt} MB"
	have=$(dpkg-query -W -f='${Status}\n' "${apt_packages[@]}" 2>/dev/null | grep -c 'install ok installed' || true)
	# A re-run with every package already installed needs no more room on /.
	if [ "$have" -lt "${#apt_packages[@]}" ]; then
		[ "$free_root" -ge 500 ] || die "need about 500 MB free on / for packages, have ${free_root} MB"
	fi

	say "Debian packages"
	apt-get update -q
	DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends "${apt_packages[@]}"
	# The stock nginx site would take port 80; kvmd-nginx runs its own instance.
	systemctl disable --now nginx.service 2>/dev/null || true

	say "Python $PY_VER (uv) and venv in $PREFIX"
	mkdir -p "$PREFIX/src"
	[ -x "$PREFIX/bootstrap/bin/uv" ] || { python3 -m venv "$PREFIX/bootstrap" && "$PREFIX/bootstrap/bin/pip" install -q uv; }
	export UV_PYTHON_INSTALL_DIR="$PREFIX/python" UV_CACHE_DIR="$PREFIX/cache"
	uv="$PREFIX/bootstrap/bin/uv"
	"$uv" python install "$PY_VER"
	[ -x "$PREFIX/venv/bin/python" ] || "$uv" venv -q -p "$PY_VER" "$PREFIX/venv"
	export VIRTUAL_ENV="$PREFIX/venv"

	say "kvmd $KVMD_TAG and ustreamer $USTREAMER_TAG sources"
	for r in kvmd:$KVMD_TAG ustreamer:$USTREAMER_TAG; do
		name=${r%%:*} tag=${r#*:}
		rm -rf "$PREFIX/src/$name"
		git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" "https://github.com/pikvm/$name" "$PREFIX/src/$name"
	done

	say "Python packages"
	"$uv" pip install -q "${python_deps[@]}"
	# The pod's 6.12 kernel has no lun.0/inquiry_string_cdrom; make kvmd-otg skip it.
	git -C "$PREFIX/src/kvmd" apply "$REPO/kvmd/kvmd-otg-inquiry-optional.patch"
	# kvmd-nbd (ISO over the network) would fail to start without pysmbc, paramiko and libnfs 6.
	git -C "$PREFIX/src/kvmd" apply "$REPO/kvmd/kvmd-nbd-optional-remotes.patch"
	# kvmd's uv-managed Python has no os.PIDFD_NONBLOCK; without this kvmd-nbd never binds an image.
	git -C "$PREFIX/src/kvmd" apply "$REPO/kvmd/kvmd-pidfd-nonblock.patch"
	"$uv" pip install -q --no-deps "$PREFIX/src/kvmd"
	(cd "$PREFIX/src/ustreamer/python" && "$uv" pip install -q .)

	say "ustreamer $USTREAMER_TAG with --skip-unchanged (kvmd/ustreamer-skip-unchanged.patch)"
	# Skips JPEG encoding of raw frames identical to the last one: a static console then
	# costs a memcmp per frame instead of a software JPEG encode.
	git -C "$PREFIX/src/ustreamer" apply "$REPO/kvmd/ustreamer-skip-unchanged.patch"
	make -C "$PREFIX/src/ustreamer" -j4 WITH_SETPROCTITLE=0 apps >/dev/null
	install -D -m 755 "$PREFIX/src/ustreamer/src/ustreamer.bin" "$PREFIX/bin/ustreamer"
	rm -rf "$PREFIX/cache"

	say "Users and groups"
	for g in kvmd kvmd-selfauth kvmd-nginx kvmd-media kvmd-pst kvmd-vnc; do add_group "$g"; done
	add_user kvmd kvmd video
	add_user kvmd-nginx kvmd-nginx kvmd

	say "Files"
	local src="$PREFIX/src/kvmd"
	mkdir -p /usr/share/kvmd /usr/lib/kvmd /etc/kvmd/override.d /etc/kvmd/nginx/ssl /var/lib/kvmd/msd /var/lib/kvmd/pst
	rm -rf /usr/share/kvmd/web /usr/share/kvmd/extras /usr/share/kvmd/keymaps
	cp -r "$src/web" "$src/extras" /usr/share/kvmd/
	cp -r "$src/contrib/keymaps" /usr/share/kvmd/keymaps
	cp -r "$src/configs/kvmd" /usr/share/kvmd/configs.default
	cp "$src/configs/nginx/"* /etc/kvmd/nginx/ 2>/dev/null || true
	# Keep local edits and passwords on a re-run.
	for f in meta.yaml override.yaml ipmipasswd vncpasswd totp.secret web.css htpasswd; do
		[ -e "/etc/kvmd/$f" ] || cp "$src/configs/kvmd/$f" "/etc/kvmd/$f"
	done
	. "$REPO/kvmd/pod-files.sh"; install_pod_files
	printf 'PIKVM_MODEL=solstice_sp8096\nPIKVM_VIDEO=tc358840\nPIKVM_BOARD=sp8096\n' > /usr/lib/kvmd/platform
	chown kvmd:kvmd /etc/kvmd/htpasswd /etc/kvmd/totp.secret
	chmod 600 /etc/kvmd/htpasswd /etc/kvmd/totp.secret

	if [ ! -s /etc/kvmd/nginx/ssl/server.crt ]; then
		openssl req -x509 -nodes -newkey rsa:2048 -days 3650 -subj "/CN=$(hostname)" \
			-keyout /etc/kvmd/nginx/ssl/server.key -out /etc/kvmd/nginx/ssl/server.crt 2>/dev/null
		chgrp kvmd-nginx /etc/kvmd/nginx/ssl/server.key
		chmod 640 /etc/kvmd/nginx/ssl/server.key
	fi

	# Replace PiKVM's default admin/admin with a random password, once.
	if [ ! -s /root/kvmd-admin-password ]; then
		pw=$(openssl rand -base64 15)
		echo "$pw" | "$PREFIX/venv/bin/kvmd-htpasswd" set admin -i -q
		(umask 077; echo "$pw" > /root/kvmd-admin-password)
	fi
	# The venv is not on PATH; link the user tools so "sudo kvmd-htpasswd set admin" works.
	for t in kvmd-htpasswd kvmd-totp; do ln -sfn "$PREFIX/venv/bin/$t" "/usr/local/bin/$t"; done

	install -D -m 644 "$REPO/kvmd/99-kvmd-pod.rules" /etc/udev/rules.d/99-kvmd-pod.rules
	udevadm control --reload
	install -D -m 644 "$REPO/kvmd/tmpfiles.conf" /etc/tmpfiles.d/kvmd.conf
	systemd-tmpfiles --create /etc/tmpfiles.d/kvmd.conf
	for u in $KVMD_UNITS $EXTRA_UNITS; do install -m 644 "$REPO/kvmd/units/$u" "/etc/systemd/system/$u"; done
	systemctl daemon-reload

	say "Config check"
	"$PREFIX/venv/bin/kvmd" -m >/dev/null && echo "kvmd config OK"
	say "Installed. Nothing started. Next: $0 default, then reboot   (admin password in /root/kvmd-admin-password)"
}

setup_msd() {
	if [ ! -e "$MSD_IMAGE" ]; then
		say "Virtual media storage: $MSD_SIZE sparse ext4 file $MSD_IMAGE"
		# Build at a temporary path so an interrupted mkfs never leaves a half-made image.
		rm -f "$MSD_IMAGE.tmp"
		truncate -s "$MSD_SIZE" "$MSD_IMAGE.tmp"
		mkfs.ext4 -q -L kvmd-msd -m 0 "$MSD_IMAGE.tmp"
		mv "$MSD_IMAGE.tmp" "$MSD_IMAGE"
	fi
	mkdir -p /var/lib/kvmd/msd
	if ! grep -qF "$FSTAB_TAG" /etc/fstab; then
		printf '%s\n%s %s ext4 loop,nofail,x-systemd.requires-mounts-for=%s,X-kvmd.otgmsd-user=kvmd 0 0\n' \
			"$FSTAB_TAG" "$MSD_IMAGE" /var/lib/kvmd/msd "$PREFIX" >> /etc/fstab
	fi
	echo "kvmd ALL=(ALL) NOPASSWD: $PREFIX/venv/bin/kvmd-helper-otgmsd-remount" > /etc/sudoers.d/kvmd.tmp
	visudo -cqf /etc/sudoers.d/kvmd.tmp && mv /etc/sudoers.d/kvmd.tmp /etc/sudoers.d/kvmd
	chmod 440 /etc/sudoers.d/kvmd
	systemctl daemon-reload
	mountpoint -q /var/lib/kvmd/msd || mount /var/lib/kvmd/msd
}

remove_msd() {
	umount /var/lib/kvmd/msd 2>/dev/null || true
	sed -i "/^$FSTAB_TAG\$/,+1d" /etc/fstab
	rm -f /etc/sudoers.d/kvmd
}

FALLBACK_UNITS="$SOLSTICE_UNITS"

do_default() {
	[ -x "$PREFIX/venv/bin/kvmd" ] || die "not installed"
	say "Making kvmd the boot default (SolsticeKVM gadget and page as fallback)"
	setup_msd
	for u in $FALLBACK_UNITS; do
		install -D -m 644 "$REPO/kvmd/solsticekvm-fallback.conf" "/etc/systemd/system/$u.d/kvmd-fallback.conf"
	done
	for u in $KVMD_UNITS $EXTRA_UNITS; do install -m 644 "$REPO/kvmd/units/$u" "/etc/systemd/system/$u"; done
	# Fixes first made by hand on the pod, now in the unit and main.yaml:
	rm -f /etc/systemd/system/kvmd-otg.service.d/solsticekvm-unbind-console.conf
	rm -f /etc/kvmd/override.d/50-solsticekvm-no-mouse-alt.yaml
	touch /etc/kvmd/default
	systemctl daemon-reload
	systemctl enable $KVMD_UNITS
	say "Done. Reboot to switch (sudo reboot). Nothing was restarted now."
}

do_undefault() {
	say "Making the SolsticeKVM gadget and page the boot default again"
	rm -f /etc/kvmd/default
	systemctl disable $KVMD_UNITS 2>/dev/null || true
	for u in $FALLBACK_UNITS; do rm -f "/etc/systemd/system/$u.d/kvmd-fallback.conf"; done
	systemctl daemon-reload
	say "Done. Reboot to switch (sudo reboot)."
}

do_status() {
	systemctl --no-pager --lines=0 status $KVMD_UNITS $SOLSTICE_UNITS solsticekvm-capture.service 2>/dev/null \
		| grep -E '^\S|Active:' || true
}

do_uninstall() {
	[ ! -e /etc/kvmd/default ] || do_undefault
	[ -e /sys/kernel/config/usb_gadget/kvmd ] && die "kvmd's gadget is live: reboot first, then uninstall"
	systemctl stop kvmd-nginx.service kvmd.service 2>/dev/null || true
	remove_msd
	say "Removing kvmd files"
	systemctl disable --now kvmd-vnc.service kvmd-nbd.service solsticekvm-mode-watch.service 2>/dev/null || true   # added by kvmd-extras.sh / install
	rm -f /etc/udev/rules.d/98-kvmd-nbd.rules /etc/modprobe.d/solsticekvm-nbd.conf /etc/modules-load.d/solsticekvm-nbd.conf
	for u in $KVMD_UNITS $EXTRA_UNITS kvmd-vnc.service kvmd-nbd.service solsticekvm-mode-watch.service; do rm -f "/etc/systemd/system/$u"; done
	systemctl daemon-reload
	rm -f /etc/udev/rules.d/99-kvmd-pod.rules /etc/tmpfiles.d/kvmd.conf /root/kvmd-admin-password
	rm -f /usr/local/bin/kvmd-htpasswd /usr/local/bin/kvmd-totp
	udevadm control --reload
	# $PREFIX may be a mount point; empty it rather than fail on removing it.
	find "$PREFIX" -mindepth 1 -delete 2>/dev/null || true
	rmdir "$PREFIX" 2>/dev/null || echo "note: $PREFIX is a mount point; remove its /etc/fstab line by hand"
	rm -rf /etc/kvmd /usr/share/kvmd /usr/lib/kvmd /var/lib/kvmd /run/kvmd /tmp/kvmd /tmp/kvmd-nginx
	for u in kvmd-nginx kvmd-vnc kvmd-nbd kvmd; do userdel "$u" 2>/dev/null || true; done
	for g in kvmd-selfauth kvmd-nginx kvmd-media kvmd-pst kvmd-vnc kvmd-nbd kvmd; do groupdel "$g" 2>/dev/null || true; done
	say "Done. Debian packages were left installed: ${apt_packages[*]}"
}

case "${1:-}" in
	install) do_install ;;
	default) do_default ;;
	undefault) do_undefault ;;
	status) do_status ;;
	uninstall) do_uninstall ;;
	*) sed -n '2,9p' "$0"; exit 2 ;;
esac
