# Installing SolsticeKVM on the pod

Two parts, each reversible on its own.

## 1. Userland (the pod's Debian)

`make-bundle.sh` collects the aarch64 builds (uStreamer 6.67, kvm-hid), v4l2-ctl and media-ctl, their
libraries from checksum-verified Debian bookworm arm64 debs, the EDID and these scripts into
`solsticekvm-bundle.tar.gz`. On the pod, as root, from the unpacked bundle:

    sh install.sh --start

It checks the bundle's SHA256SUMS, refuses to replace a unit it did not write, and installs:

| Where | What |
|---|---|
| `/usr/local/lib/solsticekvm/` | ustreamer, kvm-hid, v4l2-ctl, media-ctl, kvm-gadget.sh, hdmi-setup.sh, uninstall.sh, `lib/` |
| `/usr/local/share/solsticekvm/` | `web/index.html`, `edid-1080p60.bin` |
| `/etc/solsticekvm/token` | access code (0600), generated if absent, kept on reinstall |
| `/etc/systemd/system/` | `solsticekvm-{gadget,capture,stream,web}.service`, enabled |

No package is installed and no existing file is changed. `sh /usr/local/lib/solsticekvm/uninstall.sh`
removes it all (`--purge` also removes the token).

Services: **gadget** sets up the USB keyboard and mouse (retries until the USB controller is up);
**capture** loads the EDID and builds the media graph (retries every 30 s while the HDMI source is off);
**stream** runs uStreamer on 127.0.0.1:8080 only; **web** runs kvm-hid on 0.0.0.0:8081, which serves the
page, takes keys and mouse, and relays the stream, all behind the token. For loopback only, put
`KVM_HOST=127.0.0.1` in `/etc/solsticekvm/web.env`.

The page is `http://<pod>:8081/#token=<token>`. The token travels in clear over plain HTTP, so keep the
pod on a network you trust.

## 2. Kernel (the boot partition)

The kernel with the device-tree fixes (`kernel/sp8096-no-rmtfs.dtsi`, `kernel/sp8096-no-venus.dtsi`)
and its own modules in the ramdisk. At boot the ramdisk unpacks those modules to tmpfs (about 36 MB of
RAM) and binds them over `/lib/modules/<release>`, so the modules on the eMMC are not changed and
rolling back is one image write. With the pod on a host running fastboot:

    ssh pod@<pod> 'sync; sudo reboot bootloader'
    fastboot flash boot <image>
    fastboot reboot

Keep a copy of the boot partition taken before the write, and turn off any external auto-recovery power
cycling first.
