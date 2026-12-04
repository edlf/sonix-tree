#!/bin/sh
#
# bootmode.sh Recovery|System -- the boot record U-Boot reads: the first
# page of the "ota" partition says "ota:kernel2" (the recovery) or
# "ota:kernel" (the system). Sonix Player runs "bootmode.sh Recovery" before
# rebooting into an update (src/system/device/firmware.c).

num=$(sed -n 's/^mtd\([0-9]*\):.*"ota"$/\1/p' /proc/mtd)
[ -n "$num" ] || { echo "bootmode: no ota partition"; exit 1; }
case "$1" in
Recovery) record=ota:kernel2 ;;
*) record=ota:kernel ;;
esac
flash_erase -q "/dev/mtd$num" 0 1 || exit 1
printf '%-256s' "$record" | nandwrite -q -s 0 -p "/dev/mtd$num" -
