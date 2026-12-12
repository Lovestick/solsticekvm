#!/bin/sh
# Tap the USB keyboard Power key (HID usage 0x66) on the KVM target, through kvmd's keyboard
# gadget. Run by kvmd's "Power key" GPIO button (kvmd-extras.sh powerkey). Most OSes treat it
# like a short press of the power button: a clean shutdown, or a prompt.
# Boot keyboard report: modifiers, reserved, 6 key codes. Octal escapes for dash's printf.
set -eu
dev=/dev/kvmd-hid-keyboard
printf '\000\000\146\000\000\000\000\000' > "$dev"
sleep 0.2
printf '\000\000\000\000\000\000\000\000' > "$dev"
