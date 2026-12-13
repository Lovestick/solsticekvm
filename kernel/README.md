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

`prepare-tree.sh` resets `linux/` to the pinned commit on every run (only a `linux/` it cloned itself; it refuses any other) and refuses an `spl/` checkout that is
not at the pinned commit or has local changes, so a changed recipe is never skipped.

## Results on the pod (2026-12-11, RAM boot only)

Tested with `fastboot boot`, so nothing was written to the pod's boot partition. The test ramdisk keeps
the matching modules in a tmpfs bind-mounted over `/lib/modules/6.12.22-dirty`, so the Debian root's own
modules were left alone.

- **Boots:** the kernel starts the installed Debian 12 server root and comes up on the network.
- **HDMI-in bridge:** `tc358840` probes on CCI at `0x0f` and links to `msm_csiphy0` in the media graph.
- **CAMSS:** `qcom-camss` loads without problems. The CSID0 test pattern captures at 1920×1080 UYVY,
  60 fps, 4,147,200 bytes per frame.
- **Real HDMI source:** after the EDID from `hdmi-id-probe/make-audio-test-edid.py` is loaded, a PC
  source locks at 1080p60, unencrypted, and captures cleanly at 60.00 fps. The EDID has to be (re)loaded
  with the cable connected for hotplug to be asserted, because no bridge interrupt is wired.
- **USB HID:** with [`gadget/kvm-gadget.sh`](../gadget/kvm-gadget.sh) `kvm`, the host enumerates a keyboard
  and a mouse. The serial console cannot be bound at the same time (endpoint budget, see the script).

## Boot stalls: `rmtfs_mem` (found), and a rarer second hang (open)

About one start in three to five stalled 5 to 9 s into boot, warm or cold, including the installed Debian
with the release image. In each stall one CPU goes silent: the RCU stall detector reports it and the NMI
backtrace never answers. RAM-boot tests on 2026-12-11, logged over the USB console:

| Test | Change | Result |
|------|--------|--------|
| 7/8 | `msm`, `adv7511` blacklisted | 2 OK, 2 stalled |
| 9 | `cpufreq.off=1` (in `CONFIG_CMDLINE`, since `CONFIG_CMDLINE_FORCE=y` ignores the header) | 2 OK, 1 stalled |
| 10 | all `coresight*` modules blocked | stalled on boot 1 |
| 11 | `pcie_aspm=off`, heatsink fitted | 8 OK, 1 stalled |
| 12 | `initcall_debug` | stalled on boot 2: `qcom_rmtfs_mem_init` never returned |
| 13 | `rmtfs_mem` blocked | 12 OK, then a different hang (below) |
| 14 | `rmtfs_mem` and `venus_core`/`venus_dec`/`venus_enc` blocked, heatsink fitted | 30 of 30 OK |
| 15 | release kernel (no `initcall_debug`), `rmtfs` and `venus` disabled in the DTB, no modprobe blocks | 20 of 20 OK |

**Cause of the common stall:** the `initcall_debug` log shows `qcom_rmtfs_mem_init` starting and never
returning in the stalled boot (in good boots it finishes in about 3 ms). The probe's one call out of Linux
is `qcom_scm_assign_mem()`, which hands the region to the modem (`qcom,vmid` = MSS_MSA in `msm8996.dtsi`)
through TrustZone, so that call is the likely place it hangs. The log does not trace inside the probe, so
this is inferred, not observed. The pod has no use for the modem's remote file
system, so `sp8096-no-rmtfs.dtsi` disables the node. The tested equivalent was blocking the module
(`install rmtfs_mem /bin/false` in modprobe.d); test 15 boot-tested the device-tree form.
The `TLB sync timed out` lines seen in one earlier stall were a symptom of the dead CPU, not the cause.

**Second hang:** with `rmtfs_mem` blocked, 1 boot in 13 hung at 8.85 s with a different signature: the console
stopped completely and no RCU report printed. In flight: `venus_core`, `hci_uart` (ROME setup),
`snd_soc_apq8096`, `videodev`, `bluetooth`. Suspect: `venus_core`, which also makes TrustZone (PAS) calls
when it loads firmware. Test 14 blocked `rmtfs_mem` and the Venus modules together, with the same kernel and logging as test 13: 30 of 30 boots were clean. A 1-in-13 hang would give 30 clean boots only about 9% of the time, so Venus is the likely cause, though not proven. Blocking it costs the hardware video encoder; the KVM can stream MJPEG without it.
`sp8096-no-venus.dtsi` disables the node in the device tree; like the `rmtfs_mem` one, that form is
boot-tested in test 15: on all 20 boots `/proc/device-tree` showed both nodes `disabled` and neither
module loaded.

Temperatures were logged once per boot, not at the moment of a stall: 40 to 53 °C with the heatsink fitted,
51 to 56 °C without it. Stalls happened at both, and test 14 ran 30 clean boots at 50 to 53 °C, so heat
is unlikely to be the cause, though the stall-time temperature was never measured.

## Packing

Pack the result with Solstice-Pod-Android `kernel/scripts/pack-pod-boot.py` and the public AOSP
verity key, reusing the header geometry of `pod-linux612-boot-signed.img`. RAM-boot it first.

The release ramdisk carries its own kernel modules and copies them to the root filesystem at boot, so a
custom kernel needs a ramdisk rebuilt with matching modules.

## Device tree

`dts/apq8096-mersive-sp8096.dts` has `&camss { status = "disabled"; }` and no `tc358840` node.
The HDMI-in wiring (bridge at CCI `0x0f`, `pll_fbd = <59>`, CAMSS on CSIPHY0, QUAT_MI2S audio) is in
`hdmi-capture/bridge-diagnostic.dtsi`, which `kernel/prepare-tree.sh` appends to the end of the board DTS, followed by `hdmi-capture/camss-diagnostic.dtsi`
(the bridge dtsi alone leaves `&camss` and `&vfe_smmu` disabled).
Without it the HDMI input never probes, even with the driver built.

`CONFIG_VIDEO_TC358840=m` is silently dropped by olddefconfig unless the RFC v2 driver sources and
their Kconfig/Makefile entries are present; `build.sh` now fails if any option in `kvm.config` is dropped.

## Venus (hardware H.264) encoder fix

`venus-venc-skip-8x8-on-hfi-v3.patch` fixes a mainline 6.12 bug: the encoder always sets
`HFI_PROPERTY_PARAM_VENC_H264_TRANSFORM_8X8`, which only the HFI v4/v6 packetizer knows.
On this SoC (HFI v3) every encoder `VIDIOC_REQBUFS` failed with `EINVAL`. With the patch the pod
encodes 1080p at about 150 fps in RAM-boot tests.

**Venus is not ready to enable.** The KVM DTB keeps the node disabled (`sp8096-no-venus.dtsi`),
the modules stay blacklisted, and the KVM streams MJPEG. Loading the modules later
(`modprobe --ignore-install venus_core venus_enc` on a DTB with the node enabled) is **not**
reliable: it froze the pod in about 5 of 22 loads (3 of 12 in a boot loop, 2026-12-13). The hang
is in the firmware load path (TrustZone/SCM calls or the copy into the reserved region), and the
hardware watchdog resets the pod. A live HDMI encode also lost capture after about two minutes,
and the pod reset soon after. Use it only for testing on a RAM boot. See issue 10 for the
traces and the next debugging steps.
