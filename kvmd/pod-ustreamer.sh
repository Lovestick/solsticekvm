#!/bin/sh
# kvmd starts this instead of ustreamer, so the capture size follows the HDMI source:
# capture/hdmi-setup.sh writes the current resolution (WxH) to /run/solsticekvm/resolution.
res=$(cat /run/solsticekvm/resolution 2>/dev/null)
exec /opt/kvmd/bin/ustreamer --resolution="${res:-1920x1080}" "$@"
