# solsticekvm

Turn a retired **Mersive Solstice Pod Gen3 (SP8096)** into a network **IP-KVM**:

- **Video in:** front HDMI input (Toshiba TC358840 -> Qualcomm CAMSS), 1080p60 + stereo audio on mainline Linux 6.12.
- **Keyboard/mouse out:** front USB-C port as a USB HID gadget (configfs `f_hid`), plugged into the machine being controlled.
- **Network + power:** single PoE+ cable.
- **HDMI outputs** stay free for a local dashboard or, later, a retro-gaming mode.

Built on the community SP8096 work:
[Solstice-Pod-Linux](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux),
[Solstice-Pod-Android](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Android),
[Solstice Pod Hub](https://notadeviamameatpopsicle.github.io/Solstice-Pod-Hub/), and
[erikb-lab/solstice-pod-gen3-androidtv](https://github.com/erikb-lab/solstice-pod-gen3-androidtv).
This project is unaffiliated with Mersive.

## Status

| Piece | State |
| --- | --- |
| Fastboot access + full factory backup | Done (see [docs/backup.md](docs/backup.md)) |
| Linux 6.12.22 kernel with HDMI-in + HID gadget | In progress ([kernel/](kernel/)) |
| RAM-boot test (`fastboot boot`, nothing flashed) | Not started |
| Video stream + web KVM UI | Not started |
| Install to eMMC as default boot | Not started |
| Retro-gaming / dashboard mode on HDMI out | Later |

## Layout

- `kernel/` — patch order, KVM config fragment, Docker-based cross build.
- `docs/` — hardware access, backup procedure, safety notes, [feature roadmap](docs/ROADMAP.md).

## Acknowledgements

This project stands on other people's work. None of their code is copied into this
repository; the kernel build fetches upstream sources at build time, and the KVM software
is installed from its own packages.

| Project | Used for | License |
| --- | --- | --- |
| [Linux](https://kernel.org/) 6.12 | Kernel; the `.dtsi` files here are kernel device-tree fragments | GPL-2.0-only |
| [Solstice-Pod-Linux](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux) | SP8096 device tree, kernel patches and Debian image | GPL-2.0-only (kernel sources) |
| TC358840 RFC v2 by Armin Weiss and Hans Verkuil | HDMI-in bridge driver, applied at build time | GPL-2.0 |
| [Solstice-Pod-Android](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Android) and [Solstice Pod Hub](https://notadeviamameatpopsicle.github.io/Solstice-Pod-Hub/) | Hardware documentation, flashing know-how | Apache-2.0 |
| [erikb-lab/solstice-pod-gen3-androidtv](https://github.com/erikb-lab/solstice-pod-gen3-androidtv) | Original pod research, TWRP used for the backup | MIT |
| [µStreamer](https://github.com/pikvm/ustreamer) from the [PiKVM](https://pikvm.org/) project | MJPEG video streaming | GPL-3.0 |
| [kvmd](https://github.com/pikvm/kvmd) from the PiKVM project | Being evaluated as the KVM web UI and daemon (see [roadmap](docs/ROADMAP.md)) | GPL-3.0 |
| [ESP-KVM](https://github.com/espkvm/espkvm) | Feature ideas for the roadmap (no code used) | Apache-2.0 |

Project names are used only to give credit. This project is not affiliated with or
endorsed by PiKVM, ESP-KVM or Mersive.

## Safety

- Never flash an unsigned boot image; always `fastboot boot` (RAM-boot) a new image first.
- Never overwrite `persist`, `modem`, `bluetooth`/`bt_firmware`, `modemst1/2`, `fsg`, `aboot`.
- Run with the heatsink seated. Without it the SoC hit 82 °C within seconds under load.
- Default Debian login on the community images is `pod`/`pod`: change it before exposing a KVM.

No vendor blobs, firmware, or partition images are stored in this repository.

## License

GPL-3.0, see [LICENSE](LICENSE). Files that carry their own `SPDX-License-Identifier`
keep it: the kernel device-tree fragments in `kernel/` are GPL-2.0, as the Linux kernel
requires.
