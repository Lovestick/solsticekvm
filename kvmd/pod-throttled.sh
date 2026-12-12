#!/bin/sh
# Stand-in for the Raspberry Pi's `vcgencmd get_throttled`, called by kvmd's health info.
# The SoC throttles its clocks at 75 C, so report "throttled now" (bit 2) at or above that.
t=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -1)
if [ "${t:-0}" -ge 75000 ]; then echo throttled=0x4; else echo throttled=0x0; fi
