#!/usr/bin/env bash
# Fetch pinned sources and patch them. Usage: prepare-tree.sh <workdir>. Runs inside the build container.
set -euo pipefail
KVM_DIR=$(cd "$(dirname "$0")" && pwd)
cd "${1:?usage: prepare-tree.sh <workdir>}"
KERNEL_COMMIT=55767d6e74ef155f43fff978ad4e2f69f3f8fad7   # v6.12.22
SPL_COMMIT=d58d1acf5b4bbb7194cc9c396842b09f93ea763b      # Solstice-Pod-Linux, 2026-12-09
# [RFCv2] tc358840: add Toshiba HDMI-to-CSI bridge driver, Hans Verkuil, 2016-11-14 (GPL-2.0)
RFC_URL='https://patchwork.kernel.org/project/linux-media/patch/44d2d84d-f18d-9c80-977f-8a2b8675e70a@xs4all.nl/mbox/'
RFC_SHA256=73e39d53921f9a88357d5f1007a4fd4e41c6ee70fe8f3230bf3d633b8bed99d8

if [ ! -d linux ]; then
  git clone -q --depth 1 -b v6.12.22 https://github.com/gregkh/linux.git linux
  touch linux/.git/solsticekvm-owned
fi
# The reset and clean below discard everything in linux/, so only touch a clone this script made.
[ -f linux/.git/solsticekvm-owned ] || { echo "linux/ was not cloned by this script; move it aside or use an empty workdir" >&2; exit 1; }
[ "$(git -C linux rev-parse HEAD)" = "$KERNEL_COMMIT" ] || { echo "unexpected kernel commit" >&2; exit 1; }
if [ ! -d spl ]; then
  git init -q spl
  git -C spl fetch -q --depth 1 https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux.git "$SPL_COMMIT"
  git -C spl checkout -q FETCH_HEAD
fi
[ "$(git -C spl rev-parse HEAD)" = "$SPL_COMMIT" ] || { echo "unexpected Solstice-Pod-Linux commit in spl/" >&2; exit 1; }
[ -z "$(git -C spl status --porcelain)" ] || { echo "spl/ has local changes" >&2; exit 1; }
[ -f rfcv2.mbox ] || curl -fsSL -o rfcv2.mbox "$RFC_URL"
echo "$RFC_SHA256  rfcv2.mbox" | sha256sum -c -

SPL="$PWD/spl"; MBOX="$PWD/rfcv2.mbox"; cd linux
# Start from the pinned commit every run, so a changed recipe is never skipped or applied on top of an old one.
git reset -q --hard "$KERNEL_COMMIT"
git clean -qfdx

for p in "$SPL"/patches/000[1-4]-*.patch \
         "$SPL"/hdmi-capture/{camss-bridge-and-cleanup-wip,camss-csiphy-domain-wip,camss-vfe-domain-refcount,apq8096-quat-mi2s-tx-wip}.patch; do
  echo "apply ${p##*/}"; git apply "$p"
done

# Venus encoder on HFI v3 (msm8996): without this, every encoder REQBUFS fails (issue 10).
echo "apply venus-venc-skip-8x8-on-hfi-v3.patch"; patch -s -p1 < "$KVM_DIR/venus-venc-skip-8x8-on-hfi-v3.patch"

# HDMI-in bridge driver: original RFC v2, then the Linux 6.12 port on top
git apply --include='drivers/media/i2c/tc358840*' --include='include/media/i2c/tc358840.h' "$MBOX"
mv include/media/i2c/tc358840.h drivers/media/i2c/
patch -s -d drivers/media/i2c -p1 < "$SPL/hdmi-capture/tc358840-rfc-linux612-wip.patch"
echo 'obj-$(CONFIG_VIDEO_TC358840) += tc358840.o' >> drivers/media/i2c/Makefile
python3 - <<'PY'
p = 'drivers/media/i2c/Kconfig'
s = open(p).read()
new = '''config VIDEO_TC358840
	tristate "Toshiba TC358840 HDMI-to-CSI bridge"
	depends on VIDEO_DEV && I2C && OF
	select MEDIA_CONTROLLER
	select VIDEO_V4L2_SUBDEV_API
	select V4L2_FWNODE
	select HDMI
	select REGMAP_I2C
	help
	  Out-of-tree RFC driver for the Toshiba UH2C/D HDMI to CSI-2 bridge.

'''
key = 'config VIDEO_TC358743\n'
assert s.count(key) == 1
open(p, 'w').write(s.replace(key, new + key))
PY

D=arch/arm64/boot/dts/qcom
cp "$SPL/dts/apq8096-mersive-sp8096.dts" $D/
cp "$SPL/hdmi-capture/bridge-diagnostic.dtsi" $D/sp8096-hdmi-in.dtsi
cp "$SPL/hdmi-capture/camss-diagnostic.dtsi" $D/sp8096-camss.dtsi
# The bridge file only wires the endpoints; the camss file turns &camss and &vfe_smmu on, so it goes last.
cp "$KVM_DIR/sp8096-no-rmtfs.dtsi" "$KVM_DIR/sp8096-no-venus.dtsi" $D/
printf '#include "%s"\n' sp8096-hdmi-in.dtsi sp8096-camss.dtsi sp8096-no-rmtfs.dtsi sp8096-no-venus.dtsi >> $D/apq8096-mersive-sp8096.dts
sed -i '0,/apq8096-db820c.dtb/s//apq8096-db820c.dtb apq8096-mersive-sp8096.dtb/' $D/Makefile
cp "$SPL/config/sp8096_mainline_defconfig" arch/arm64/configs/
rm -f ../.patched   # marker from older versions of this script
