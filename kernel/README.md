# Kernel

Base: Linux **v6.12.22** (`gregkh/linux`, commit `55767d6e74ef155f43fff978ad4e2f69f3f8fad7`) with
`config/sp8096_mainline_defconfig` and `dts/apq8096-mersive-sp8096.dts` from Solstice-Pod-Linux,
plus [`kvm.config`](kvm.config).

## Patch order (checked against v6.12.22)

From Solstice-Pod-Linux:

1. `patches/0001`–`0004` — apply cleanly.
2. `hdmi-capture/apq8096-quat-mi2s-tx-wip.patch` — apply **instead of** `patches/0005`
   (it is a superset: both diff against vanilla `sound/soc/qcom/apq8096.c`).
3. `hdmi-capture/camss-bridge-and-cleanup-wip.patch`, `camss-csiphy-domain-wip.patch`,
   `camss-vfe-domain-refcount.patch` — apply cleanly.
4. Skip `camss-null-domain-wip.patch` (already folded into the bridge patch).
5. `camss-initramfs-wip.patch` — RAM-boot test builds only.
6. `tc358840-rfc-linux612-wip.patch` — applies to the Nov 2016 TC358840 RFC v2 driver files
   (`tc358840.c`, `tc358840.h`, plus upstream `tc358840_regs.h`; RFC v2 is patchwork 9427327), which must be fetched separately
   into `drivers/media/i2c/` with Kconfig/Makefile entries (`VIDEO_TC358840`).

## Building

`build.sh` runs the cross build in a Debian container, so the host needs only Docker.
Pack the result with Solstice-Pod-Android `kernel/scripts/pack-pod-boot.py` and the public AOSP
verity key, reusing the header geometry of `pod-linux612-boot-signed.img`. RAM-boot it first.

## Device tree

`dts/apq8096-mersive-sp8096.dts` has `&camss { status = "disabled"; }` and no `tc358840` node.
The HDMI-in wiring (bridge at CCI `0x0f`, `pll_fbd = <59>`, CAMSS on CSIPHY0, QUAT_MI2S audio) is in
`hdmi-capture/bridge-diagnostic.dtsi`, which must be `#include`d at the end of the board DTS, followed by `hdmi-capture/camss-diagnostic.dtsi`
(the bridge dtsi alone leaves `&camss` and `&vfe_smmu` disabled).
Without it the HDMI input never probes, even with the driver built.

`CONFIG_VIDEO_TC358840=m` is silently dropped by olddefconfig unless the RFC v2 driver sources and
their Kconfig/Makefile entries are present.
