#!/bin/bash
# Build the SolsticeKVM base on the pod itself and install it, instead of a cross-built bundle:
# kvm-hid (web/kvm-hid.c), uStreamer 6.67 with the skip-unchanged patch, the 1080p60 EDID
# (Solstice-Pod-Linux's generator, pinned), and Debian's v4l2-ctl/media-ctl. Then runs the
# same make-bundle.sh + install.sh as the bundle route. Run as root from a checkout.
#   sudo ./install/build-native.sh [--start]
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
USTREAMER_TAG=v6.67
SPL_COMMIT=d58d1acf5b4bbb7194cc9c396842b09f93ea763b   # Solstice-Pod-Linux, same pin as kernel/prepare-tree.sh
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
	git ca-certificates gcc make pkg-config libevent-dev libjpeg62-turbo-dev v4l-utils python3
W=$(mktemp -d /var/tmp/solsticekvm-build.XXXXXX)
trap 'rm -rf "$W"' EXIT

echo "== uStreamer $USTREAMER_TAG"
git -c advice.detachedHead=false clone -q --depth 1 --branch "$USTREAMER_TAG" https://github.com/pikvm/ustreamer "$W/ustreamer"
git -C "$W/ustreamer" apply "$REPO/kvmd/ustreamer-skip-unchanged.patch"
make -C "$W/ustreamer" -j4 WITH_SETPROCTITLE=0 apps >/dev/null

echo "== kvm-hid"
gcc -O2 -Wall -Wextra -Werror -std=gnu11 -o "$W/kvm-hid" "$REPO/web/kvm-hid.c" -levent

echo "== EDID (1080p60 + stereo LPCM)"
git init -q "$W/spl"
git -C "$W/spl" fetch -q --depth 1 https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux.git "$SPL_COMMIT"
git -C "$W/spl" checkout -q FETCH_HEAD -- hdmi-id-probe/make-audio-test-edid.py hdmi-id-probe/make-test-edid.py
python3 "$W/spl/hdmi-id-probe/make-audio-test-edid.py" "$W/edid-1080p60.bin"
[ "$(stat -c %s "$W/edid-1080p60.bin")" = 256 ] || { echo "EDID generation failed" >&2; exit 1; }

echo "== bundle + install"
# Native binaries use the system libraries; make-bundle.sh wants a library folder, so give it
# one entry that points at the real libevent_core (it would otherwise add its own symlink).
mkdir -p "$W/nolibs"
ln -s "$(ls /usr/lib/aarch64-linux-gnu/libevent_core-2.1.so.7)" "$W/nolibs/libevent_core-2.1.so.7"
(cd "$W" && sh "$REPO/install/make-bundle.sh" "$REPO" ustreamer/src/ustreamer.bin kvm-hid \
	/usr/bin/v4l2-ctl /usr/bin/media-ctl nolibs edid-1080p60.bin >/dev/null)
(cd "$W/solsticekvm-bundle" && sh install.sh "$@")
