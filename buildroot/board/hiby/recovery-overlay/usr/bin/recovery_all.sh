#!/bin/sh
#
# recovery_all.sh 0|1 -- the factory reset: deletes everything on the
# userdata partition (/usr/data), or everything but the stock player's track
# database (usrlocal_media.db) with 1. Run by S39_recovery.recovery at boot
# when Sonix Player left the note for it, and by Zee's Recovery.
#
# When userdata cannot be mounted, a full reset (0) formats the partition
# instead (ubiformat keeps the erase counters); the main system makes its
# volume again at its next start. A partial one (1) then fails.

DATA=/usr/data
keep=$1
[ "$keep" = 0 ] || [ "$keep" = 1 ] || { echo "usage: $0 0|1"; exit 1; }

if grep -q " $DATA " /proc/mounts; then
	# Only this file system: nothing mounted below it is touched.
	find "$DATA" -xdev -mindepth 1 -maxdepth 1 | while read -r f; do
		[ "$keep" = 1 ] && [ "${f##*/}" = usrlocal_media.db ] && continue
		rm -rf "$f"
	done
	sync
	echo "factory reset: $DATA cleared"
	exit 0
fi

[ "$keep" = 0 ] || { echo "factory reset: $DATA is not mounted"; exit 1; }
num=$(sed -n 's/^mtd\([0-9]*\):.*"userdata"$/\1/p' /proc/mtd)
[ -n "$num" ] || { echo "factory reset: no userdata partition"; exit 1; }
ubidetach -m "$num" 2>/dev/null
if command -v ubiformat >/dev/null; then
	ubiformat -y -q "/dev/mtd$num" || exit 1
else
	flash_erase "/dev/mtd$num" 0 0 || exit 1
fi
echo "factory reset: mtd$num (userdata) formatted"
