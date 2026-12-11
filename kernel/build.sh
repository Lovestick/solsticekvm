#!/usr/bin/env bash
# Cross-build the SP8096 KVM kernel inside Docker. Usage: kernel/build.sh <workdir>
set -euo pipefail
WORK="${1:?usage: build.sh <workdir>}"; HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$WORK"
docker run --rm -v "$WORK":/w -v "$HERE":/kvm:ro -w /w debian:bookworm bash -euc '
apt-get update -qq
apt-get install -y -qq git make bc bison flex libssl-dev cpio kmod gcc-aarch64-linux-gnu python3 >/dev/null
[ -d linux ] || git clone -q --depth 1 -b v6.12.22 https://github.com/gregkh/linux.git linux
[ -d spl ] || git clone -q --depth 1 https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux.git spl
cd linux
if [ ! -f .kvm-patched ]; then
  for p in ../spl/patches/000{1,2,3,4}-*.patch \
           ../spl/hdmi-capture/apq8096-quat-mi2s-tx-wip.patch \
           ../spl/hdmi-capture/camss-bridge-and-cleanup-wip.patch \
           ../spl/hdmi-capture/camss-csiphy-domain-wip.patch \
           ../spl/hdmi-capture/camss-vfe-domain-refcount.patch; do
    echo "apply $p"; git apply "$p"
  done
  touch .kvm-patched
fi
# TODO: drop TC358840 RFC v2 sources into drivers/media/i2c and apply ../spl/hdmi-capture/tc358840-rfc-linux612-wip.patch
cp ../spl/dts/apq8096-mersive-sp8096.dts ../spl/hdmi-capture/bridge-diagnostic.dtsi ../spl/hdmi-capture/camss-diagnostic.dtsi arch/arm64/boot/dts/qcom/
# Board DTS ships with &camss disabled and no TC358840 node; the bridge wiring lives in the dtsi.
grep -q bridge-diagnostic.dtsi arch/arm64/boot/dts/qcom/apq8096-mersive-sp8096.dts || \
  printf '#include "bridge-diagnostic.dtsi"\n#include "camss-diagnostic.dtsi"\n' >> arch/arm64/boot/dts/qcom/apq8096-mersive-sp8096.dts
grep -q apq8096-mersive-sp8096 arch/arm64/boot/dts/qcom/Makefile || \
  echo "dtb-\$(CONFIG_ARCH_QCOM) += apq8096-mersive-sp8096.dtb" >> arch/arm64/boot/dts/qcom/Makefile
cp ../spl/config/sp8096_mainline_defconfig arch/arm64/configs/
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
make O=../out sp8096_mainline_defconfig
scripts/kconfig/merge_config.sh -m -O ../out ../out/.config /kvm/kvm.config
make O=../out olddefconfig
make O=../out -j"$(nproc)" Image.gz dtbs modules
'
ls -la "$WORK/out/arch/arm64/boot/Image.gz"
