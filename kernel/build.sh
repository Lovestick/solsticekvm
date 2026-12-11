#!/usr/bin/env bash
# Cross-build the SP8096 KVM kernel in Docker.
# Usage: kernel/build.sh <workdir>     CONFIG_ONLY=1 stops after the config check.
# CPUS, MEM and JOBS limit the build so the host's other services stay responsive.
set -euo pipefail
WORK="$(mkdir -p "${1:?usage: build.sh <workdir>}" && cd "$1" && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
docker build -q -t sp8096-kbuild - < "$HERE/Dockerfile"
run() { docker run --rm --cpus "${CPUS:-3}" --cpu-shares 256 -m "${MEM:-8g}" -u "$(id -u):$(id -g)" \
  -e HOME=/tmp -e ARCH=arm64 -e CROSS_COMPILE=aarch64-linux-gnu- -e JOBS="${JOBS:-3}" \
  -v "$WORK":/w -v "$HERE":/kvm:ro -w /w "$@"; }

run sp8096-kbuild bash /kvm/prepare-tree.sh /w

run --network none -w /w/linux sp8096-kbuild bash -euc '
mkdir -p ../out
make -s O=../out sp8096_mainline_defconfig
scripts/kconfig/merge_config.sh -m -O ../out ../out/.config /kvm/kvm.config >/dev/null
make -s O=../out olddefconfig
# olddefconfig silently drops options whose dependencies are unmet, so check each one
bad=0
while read -r l; do
  case "$l" in CONFIG_*=*|"# CONFIG_"*" is not set") grep -qxF "$l" ../out/.config || { echo "dropped: $l" >&2; bad=1; } ;; esac
done < /kvm/kvm.config
[ $bad = 0 ]
echo "release: $(make -s O=../out kernelrelease)"'
[ -z "${CONFIG_ONLY:-}" ] || exit 0

run --network none -w /w/linux sp8096-kbuild bash -euc 'nice -n 15 make O=../out -j"$JOBS" Image.gz qcom/apq8096-mersive-sp8096.dtb modules'
ls -l "$WORK/out/arch/arm64/boot/Image.gz" "$WORK/out/arch/arm64/boot/dts/qcom/apq8096-mersive-sp8096.dtb"
