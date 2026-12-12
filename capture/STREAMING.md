# Streaming the capture with uStreamer

The CAMSS capture node is **multi-planar** (`V4L2_CAP_VIDEO_CAPTURE_MPLANE`). Debian 12's `ustreamer`
package (4.9) only opens single-planar devices and fails with `Video capture not supported by the device`.
uStreamer 6.x supports multi-planar capture (`CAP: Using capture type: multi-planar`).

## Build (cross, on the build host)

Source: the `pikvm/ustreamer` release tarball (tested with v6.67). Build against Debian 12 arm64 packages,
checked against the bookworm `Packages` index: `libevent-dev`, `libjpeg62-turbo-dev`, `libevent-2.1-7`,
`libevent-pthreads-2.1-7`, `libjpeg62-turbo`. Unpack them with `dpkg-deb -x` into a sysroot, then in the
`pod-kbuild` container (Debian 12, `aarch64-linux-gnu-gcc`):

```sh
make PKG_CONFIG=/bin/true CC=aarch64-linux-gnu-gcc WITH_SETPROCTITLE=0 \
  CFLAGS="-O2 -I$SYSROOT/usr/include -I$SYSROOT/usr/include/aarch64-linux-gnu" \
  LDFLAGS="-L$SYSROOT/usr/lib/aarch64-linux-gnu -Wl,-rpath-link,$SYSROOT/usr/lib/aarch64-linux-gnu"
```

`WITH_SETPROCTITLE=0` drops the `libbsd` dependency. The binary needs `libjpeg.so.62`,
`libevent-2.1.so.7` and `libevent_pthreads-2.1.so.7`; the last one also wants `libevent_core-2.1.so.7`.
For a test without installing packages, a `libevent_core-2.1.so.7` symlink to `libevent-2.1.so.7` works,
because `libevent-2.1` contains the core API. An install should use the Debian packages instead.

uStreamer 6 names its threads (`main`, `http`, `stream`), so `pkill -x ustreamer` misses it: stop it by
PID.

## Measured (2026-12-11, RAM boot of the test 15 kernel, source an Unraid server at 1080p60, heatsink fitted)

```sh
ustreamer --device /dev/kvm-video --resolution 1920x1080 --format UYVY --workers W --quality Q --desired-fps F
```

| Workers | Quality | Desired fps | Delivered fps | CPU busy (4 cores) | JPEG size | Temp |
|---|---|---|---|---|---|---|
| 4 | 80 | max | 38 | 64% | 218 KB | 56 °C |
| 4 | 60 | max | 39 | 63% | 168 KB | 57 °C |
| 4 | 80 | 30 | 29 | 50% | 218 KB | 56 °C |
| 3 | 70 | 20 | 19 | 32% | 190 KB | 52 °C |

Delivered fps was counted by a client on the pod itself (`curl` of `/stream`), so it includes that
client's load. The CPU JPEG encoder tops out near 40 fps at 1080p. 30 fps at quality 80 is about 6.5 MB/s
(52 Mbit/s) on the network.
