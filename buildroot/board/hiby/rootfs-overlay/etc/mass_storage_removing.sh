#!/bin/sh
#
# mdev (mdev.conf): a USB disk went away. What mass_storage_inserting.sh
# mounted for it goes too.

sync
for d in /tmp/mass_storage/"$MDEV"*; do
	[ -d "$d" ] || continue
	umount -l "$d" 2>/dev/null
	rmdir "$d"
done
