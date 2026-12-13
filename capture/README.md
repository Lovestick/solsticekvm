# HDMI capture setup

`hdmi-setup.sh` brings up HDMI capture on the pod in one step: it loads the `tc358840` bridge and
`qcom_camss` drivers, loads a 1080p60-max EDID, waits for the source to lock, builds the CAMSS media graph
for 1920×1080 UYVY and links the capture node to `/dev/kvm-video`. Run it as root, with the HDMI source
connected and awake. Running it again resets the graph.

```sh
sudo ./hdmi-setup.sh /usr/local/share/solsticekvm/edid-1080p60.bin
```

The script needs `v4l2-ctl` and `media-ctl` (Debian `v4l-utils`). For a test without installing them,
point `V4L2CTL` and `MEDIACTL` at copies, for example in `/run`.

**EDID:** make it with `hdmi-id-probe/make-audio-test-edid.py` from Solstice-Pod-Linux. It offers 1080p60
(VIC 16) as the native and largest mode, plus 640×480, with stereo LPCM audio. The bridge has no interrupt
wired, so the EDID has to be loaded with the cable connected: loading it is what asserts hotplug.

**Tested** (2026-12-11, RAM boot of the test 15 kernel, source an Unraid server): from both drivers unloaded, the
script finished in 3 s, the source locked at 1080p60, and capture ran at 60 fps.

**Unraid console cut off:** the Unraid host sized its text console for a 4K screen (480×135 characters) when it
booted. A 1080p EDID loaded later changes the video mode but not the console size, so only part of the
console shows. The host has to boot while the pod already offers the 1080p EDID (the pod set up at boot,
before the host), or the host needs a fixed console mode of its own.

## Following the source resolution

`hdmi-setup.sh` captures at whatever resolution the source sends, not only 1080p, and
writes it to `/run/solsticekvm/resolution`. With kvmd, `solsticekvm-mode-watch.service`
(`kvmd/pod-mode-watch.sh`) checks the bridge every 2 s. When the source switches, for
example from a 1024x768 BIOS screen to the 1080p console, it rebuilds the capture graph
without reloading the EDID and restarts ustreamer at the new size. That takes a few
seconds of "no signal". `make-edid.py 720p|1024x768 OUT.bin` writes a one-mode EDID for
testing this. The legacy fallback page still captures 1080p only.
