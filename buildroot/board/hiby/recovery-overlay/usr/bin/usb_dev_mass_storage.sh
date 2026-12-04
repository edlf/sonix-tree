#!/bin/sh
#
# usb_dev_mass_storage.sh start|stop DISK
#
# Shows DISK (the microSD card, /dev/mmcblkN) to the computer as a USB disk:
# a configfs gadget "android0" with one mass storage function. Zee's
# Recovery unmounts the card first, and stops adb first if it was on (one
# gadget at a time on the controller).

G=/sys/kernel/config/usb_gadget/android0

start() {
	disk=$1
	[ -b "$disk" ] || { echo "usb storage: $disk is not a block device"; exit 1; }
	[ -d /sys/kernel/config/usb_gadget ] || mount -t configfs none /sys/kernel/config
	[ -d "$G" ] && { echo "usb storage: already on"; exit 1; }
	mkdir "$G" || exit 1
	cd "$G" || exit 1
	# The Linux Foundation's IDs for a configfs gadget.
	echo 0x1d6b >idVendor
	echo 0x0104 >idProduct
	echo 0x0200 >bcdUSB
	echo 0x0100 >bcdDevice
	echo 0x00 >bDeviceClass
	mkdir strings/0x409
	echo "Sonix" >strings/0x409/manufacturer
	echo "Zee's Recovery" >strings/0x409/product
	echo "zees_recovery" >strings/0x409/serialnumber
	mkdir configs/c.1 configs/c.1/strings/0x409
	echo 500 >configs/c.1/MaxPower
	echo 0x80 >configs/c.1/bmAttributes
	echo storage >configs/c.1/strings/0x409/configuration
	mkdir functions/mass_storage.0
	echo 0 >functions/mass_storage.0/lun.0/ro
	echo 1 >functions/mass_storage.0/lun.0/removable
	echo 0 >functions/mass_storage.0/lun.0/cdrom
	echo "$disk" >functions/mass_storage.0/lun.0/file || exit 1
	ln -s functions/mass_storage.0 configs/c.1
	ls /sys/class/udc/ >UDC || exit 1
	echo "usb storage: $disk on USB"
}

stop() {
	[ -d "$G" ] || exit 0
	echo "" >"$G/UDC" 2>/dev/null
	rm -f "$G/configs/c.1/mass_storage.0"
	rmdir "$G/functions/mass_storage.0" "$G/configs/c.1/strings/0x409" "$G/configs/c.1" \
		"$G/strings/0x409" "$G"
	echo "usb storage: off"
}

case "$1" in
start) start "$2" ;;
stop) stop ;;
*) echo "Usage: $0 {start|stop} DISK"; exit 1 ;;
esac
