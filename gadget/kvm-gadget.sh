#!/bin/sh
# Set up the pod's front USB-C port as a USB gadget, through configfs.
# Usage: kvm-gadget.sh kvm [image]   keyboard + absolute mouse, plus a USB drive if an image is given
#        kvm-gadget.sh debug         serial console only (ttyGS0 on the pod, ttyACM0 on the host)
#        kvm-gadget.sh off           unbind the port
#
# The port's controller (7600000.usb) has 3 IN endpoints besides ep0. The serial console takes 2
# (notify + data) and each HID function takes 1, so the console and the keyboard + mouse cannot be bound
# together; kvm mode leaves the console out. HID functions use no OUT endpoint (no_out_endpoint=1), and the
# keyboard's LED reports arrive over ep0 instead.
# Tested on the pod: debug mode, and kvm mode without an image (the host saw a keyboard and a mouse).
# The image option fits the endpoint budget but is untested.
set -eu
G=/sys/kernel/config/usb_gadget/kvm
mode=${1:?usage: kvm-gadget.sh kvm [image] | debug | off}
image=${2:-}

# Check everything before unbinding, so a typo never drops a working console or keyboard.
case "$mode" in kvm|debug|off) ;; *) echo "unknown mode: $mode" >&2; exit 2 ;; esac
if [ -n "$image" ]; then
	[ "$mode" = kvm ] || { echo "an image only goes with kvm mode" >&2; exit 2; }
	[ -f "$image" ] && [ -r "$image" ] || { echo "cannot read image: $image" >&2; exit 2; }
fi
[ -n "$(ls /sys/class/udc 2>/dev/null)" ] || { echo "no USB device controller" >&2; exit 1; }

mountpoint -q /sys/kernel/config || mount -t configfs configfs /sys/kernel/config
mkdir -p "$G"
[ -z "$(cat "$G/UDC" 2>/dev/null)" ] || echo "" > "$G/UDC"
for l in "$G"/configs/c.1/*.*; do [ -L "$l" ] && rm "$l"; done

[ "$mode" = off ] && exit 0

echo 0x1d6b > "$G/idVendor"     # Linux Foundation
echo 0x0104 > "$G/idProduct"    # Multifunction Composite Gadget
mkdir -p "$G/strings/0x409" "$G/configs/c.1/strings/0x409"
echo solsticekvm > "$G/strings/0x409/manufacturer"
echo "Pod KVM" > "$G/strings/0x409/product"
echo 250 > "$G/configs/c.1/MaxPower"

# hid <name> <protocol> <subclass> <report length> <report descriptor as printf escapes>
hid() {
	f="$G/functions/hid.$1"
	if [ ! -d "$f" ]; then
		mkdir "$f"
		echo "$2" > "$f/protocol"
		echo "$3" > "$f/subclass"
		echo "$4" > "$f/report_length"
		echo 1 > "$f/no_out_endpoint"
		printf "$5" > "$f/report_desc"
	fi
	ln -s "$f" "$G/configs/c.1/"
}

case "$mode" in
debug)
	mkdir -p "$G/functions/acm.usb0"
	ln -s "$G/functions/acm.usb0" "$G/configs/c.1/"
	;;
kvm)
	# Boot keyboard: 8-byte reports (modifiers, reserved, 6 key codes), 5 LED bits out.
	hid kbd 1 1 8 '\x05\x01\x09\x06\xa1\x01\x05\x07\x19\xe0\x29\xe7\x15\x00\x25\x01\x75\x01\x95\x08\x81\x02\x95\x01\x75\x08\x81\x03\x95\x05\x75\x01\x05\x08\x19\x01\x29\x05\x91\x02\x95\x01\x75\x03\x91\x03\x95\x06\x75\x08\x15\x00\x25\x65\x05\x07\x19\x00\x29\x65\x81\x00\xc0'
	# Absolute mouse: 6-byte reports (3 buttons, X and Y in 0..32767, wheel), so clicks land where the
	# web page says without tracking the host's pointer acceleration.
	hid mouse 0 0 6 '\x05\x01\x09\x02\xa1\x01\x09\x01\xa1\x00\x05\x09\x19\x01\x29\x03\x15\x00\x25\x01\x95\x03\x75\x01\x81\x02\x95\x01\x75\x05\x81\x03\x05\x01\x09\x30\x09\x31\x15\x00\x26\xff\x7f\x75\x10\x95\x02\x81\x02\x09\x38\x15\x81\x25\x7f\x75\x08\x95\x01\x81\x06\xc0\xc0'
	if [ -n "$image" ]; then
		f="$G/functions/mass_storage.usb0"
		mkdir -p "$f"
		echo 1 > "$f/lun.0/removable"
		echo 1 > "$f/lun.0/ro"
		echo "$image" > "$f/lun.0/file"
		ln -s "$f" "$G/configs/c.1/"
	fi
	;;
*)
	echo "unknown mode: $mode" >&2; exit 2
	;;
esac

ls /sys/class/udc | head -n1 > "$G/UDC"
