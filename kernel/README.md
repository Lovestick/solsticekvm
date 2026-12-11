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
6. `tc358840-rfc-linux612-wip.patch` — applies cleanly on top of the November 2016 TC358840 RFC v2
   driver ([patchwork 9427327](https://patchwork.kernel.org/project/linux-media/patch/44d2d84d-f18d-9c80-977f-8a2b8675e70a@xs4all.nl/)).
   Only the driver files are taken from that posting; the Kconfig and Makefile entries are ours.

The board DTS includes `hdmi-capture/bridge-diagnostic.dtsi`, which wires the bridge to CAMSS and the I2S input. It also includes `hdmi-capture/camss-diagnostic.dtsi`, because the board DTS disables `&camss` and `&vfe_smmu` and the bridge file does not turn them back on.

## Building

```bash
kernel/build.sh ~/solstice-build                  # full build
CONFIG_ONLY=1 kernel/build.sh ~/solstice-build    # fetch, patch and check the config only
```

The build runs in a Debian container, so the host needs only Docker. `prepare-tree.sh` pins every source
by commit or checksum. The default limits are 3 CPUs, 3 jobs and 8 GB of RAM (`CPUS`, `JOBS`, `MEM`).

**State:** the patches apply, the config resolves, and the device tree, the TC358840 driver and CAMSS compile.
Nothing has been booted on a pod yet.

## Packing

Pack the result with Solstice-Pod-Android `kernel/scripts/pack-pod-boot.py` and the public AOSP
verity key, reusing the header geometry of `pod-linux612-boot-signed.img`. RAM-boot it first.

The release ramdisk carries its own kernel modules and copies them to the root filesystem at boot, so a
custom kernel needs a ramdisk rebuilt with matching modules.
