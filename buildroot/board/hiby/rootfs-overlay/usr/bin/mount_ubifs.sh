#!/bin/sh
#
# mount_ubifs.sh PARTITION DIR -- mounts volume 0 of the UBI on the MTD
# partition named PARTITION on DIR (S21mount_ubifs: userdata on /usr/data).
#
# An empty partition (new, or formatted by a factory reset) gets a UBI and
# one volume filling it, so the first start after either has a /usr/data.
# One that is attached but cannot be mounted is erased and made again, once:
# the player cannot run without /usr/data, and the stock firmware did the
# same. Zee's Recovery never does this (its S21userdata only mounts), nor does
# a system started from the microSD card: userdata is the flash system's too,
# and the fault may be the card's kernel. That one gets an empty DIR in
# memory instead, until it is switched off.

part=$1
dir=$2
[ -n "$part" ] && [ -n "$dir" ] || { echo "usage: $0 PARTITION DIR"; exit 1; }

num=$(sed -n "s/^mtd\([0-9]*\):.*\"$part\"\$/\1/p" /proc/mtd)
[ -n "$num" ] || { echo "mount_ubifs: no $part partition"; exit 1; }

# The UBI device attached to mtd$num, if any.
ubi_of() {
	for d in /sys/class/ubi/ubi[0-9]*; do
		[ -f "$d/mtd_num" ] && [ "$(cat "$d/mtd_num")" = "$num" ] && { echo "${d##*/}"; return 0; }
	done
	return 1
}

# wait_for PATH: mdev makes the node a moment after the kernel.
wait_for() {
	n=100
	while [ ! -e "$1" ] && [ $n -gt 0 ]; do
		sleep 0.02
		n=$((n - 1))
	done
	[ -e "$1" ]
}

attach() {
	ubi=$(ubi_of) && return 0
	wait_for /dev/ubi_ctrl
	ubiattach -m "$num" >/dev/null || return 1
	ubi=$(ubi_of)
}

attach_and_mount() {
	attach || return 1
	wait_for "/dev/$ubi" || return 1
	if [ ! -e "/sys/class/ubi/$ubi/${ubi}_0" ]; then
		echo "mount_ubifs: $part has no volume: making one"
		ubimkvol "/dev/$ubi" -N user_data -m || return 1
	fi
	wait_for "/dev/${ubi}_0" || return 1
	mkdir -p "$dir"
	mount -o sync -t ubifs "/dev/${ubi}_0" "$dir"
}

grep -q " ${dir%/} ubifs " /proc/mounts && exit 0
attach_and_mount && exit 0

# The root fs is on a card: its device, as MAJOR:MINOR, is an mmcblk.
root_on_card() {
	root=$(mountpoint -d /) || return 1
	case "$(readlink "/sys/dev/block/$root")" in
	*/mmcblk*) return 0 ;;
	esac
	return 1
}

if root_on_card; then
	echo "mount_ubifs: $part cannot be mounted: left as it is, $dir is in memory"
	mount -t tmpfs -o size=8m,mode=0755 tmpfs "$dir"
	exit
fi

echo "mount_ubifs: $part cannot be mounted: erasing it and starting again"
umount "$dir" 2>/dev/null
ubidetach -m "$num" 2>/dev/null
if command -v ubiformat >/dev/null; then
	ubiformat -y -q "/dev/mtd$num"
else
	flash_erase -q "/dev/mtd$num" 0 0
fi
attach_and_mount
