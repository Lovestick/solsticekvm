# solsticekvm

Turn a retired **Mersive Solstice Pod Gen3** into a PoE-powered IP-KVM running
[PiKVM](https://pikvm.org/)'s software. These pods turn up cheaply on eBay, and they
already have the HDMI input, USB-C port and PoE+ that a KVM needs.

This is a hobby project and isn't connected to Mersive.

## What it can do

- **See the screen and use the keyboard and mouse** from a browser, including the BIOS and boot menus.
- **Boot from an ISO file** you upload or point to on your network, as if you had plugged in a USB stick.
- **Turn the computer on** with Wake-on-LAN, or press its power button over USB.
- **Alert your phone** if the computer crashes, and keep a short video of the screen from just before the crash.
- **Look after itself.** If the pod freezes it restarts by itself, and if the video stops it fixes the video.
- **Extras:** copy text off the screen, connect with a VNC app, sign in with two-factor codes, and graph the pod's health.

If you've used a PiKVM, the web page will look familiar.

## What you need

- A Solstice Pod Gen3 (model SP8096), **with its heatsink on**.
- A PoE+ network switch, or the pod's power adapter, and a network cable.
- An HDMI cable and a USB-C cable from the pod to the computer you want to control.
- A Linux PC for the one-time setup. The first time, you have to open the pod's case to press a button inside.

## Setting it up

You set it up once. It takes an afternoon, and every step can be undone.

1. Back up the pod's original software.
2. Put Linux on the pod.
3. Run the installer: `sudo ./setup.sh install`.
4. Open `https://<your pod>/` in a browser and sign in.

The full instructions are in **[docs/INSTALL.md](docs/INSTALL.md)**. To update later, run `sudo ./setup.sh update`.
If the update breaks something, it puts the old version back by itself.

## Using it away from home

Don't put the pod on the open internet. Connect to your home network with a VPN
(such as WireGuard or Tailscale) and open the pod's page as you would at home.

## Please be careful

- Keep the heatsink on. Without it, the pod overheats within seconds.
- Change the default password (`pod`/`pod`) before you use it.
- Follow the install guide's warnings about flashing, because a wrong step can brick the pod.

## Learn more

- [Install guide](docs/INSTALL.md)
- [Logins and password resets](docs/LOGIN.md)
- [Technical details](docs/TECHNICAL.md): hardware, settings, project layout and credits
- [What's next](docs/ROADMAP.md)

This project builds on community work on this pod, mainly
[Solstice-Pod-Linux](https://github.com/NotADevIAmaMeatPopsicle/Solstice-Pod-Linux) and the
[Solstice Pod Hub](https://notadeviamameatpopsicle.github.io/Solstice-Pod-Hub/), and on
[PiKVM](https://pikvm.org/). Full credits are in [docs/TECHNICAL.md](docs/TECHNICAL.md#acknowledgements).

## License

GPL-3.0. See [LICENSE](LICENSE). The kernel device-tree files in `kernel/` keep their own GPL-2.0 license.
