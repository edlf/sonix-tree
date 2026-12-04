#!/bin/sh
#
# mdev (mdev.conf): a USB disk (sdX, sdXN) came in. It is mounted on
# /tmp/mass_storage/<name>.

[ -b "/dev/$MDEV" ] || exit 0
mkdir -p "/tmp/mass_storage/$MDEV"
mount -o sync "/dev/$MDEV" "/tmp/mass_storage/$MDEV" || rmdir "/tmp/mass_storage/$MDEV"
