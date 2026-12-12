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
# Tested on the pod: debug mode, and kvm mode without an image (an Unraid 6.18 host registered a keyboard and a
# mouse, and keys typed through web/kvm-hid reached its console).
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

# hid <name> <protocol> <subclass> <report length> <report descriptor as printf octal escapes>
# Octal, not \xHH: dash (Debian's /bin/sh) printf does not understand \x and would write the text.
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
	hid kbd 1 1 8 '\005\001\011\006\241\001\005\007\031\340\051\347\025\000\045\001\165\001\225\010\201\002\225\001\165\010\201\003\225\005\165\001\005\010\031\001\051\005\221\002\225\001\165\003\221\003\225\006\165\010\025\000\045\145\005\007\031\000\051\145\201\000\300'
	# Absolute mouse: 6-byte reports (3 buttons, X and Y in 0..32767, wheel), so clicks land where the
	# web page says without tracking the host's pointer acceleration.
	hid mouse 0 0 6 '\005\001\011\002\241\001\011\001\241\000\005\011\031\001\051\003\025\000\045\001\225\003\165\001\201\002\225\001\165\005\201\003\005\001\011\060\011\061\025\000\046\377\177\165\020\225\002\201\002\011\070\025\201\045\177\165\010\225\001\201\006\300\300'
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
