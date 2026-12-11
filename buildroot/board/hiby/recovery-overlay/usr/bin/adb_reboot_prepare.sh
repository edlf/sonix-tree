#!/bin/sh
#
# The recovery's version of the system's adb_reboot_prepare.sh, run by adbd
# before "adb reboot [bootloader|recovery|...]" restarts the device
# (board/hiby/patches/android-tools/0101): adbd reboots with the raw syscall,
# so init's shutdown (umount -a) never runs.
#
# Zee's Recovery mounts the card only for an operation, read-only but for a
# backup (and the old bootloader's copy), and unmounts it when the operation
# ends. A reboot sent from the PC in the middle of a backup would still cut
# it off with the card mounted read-write, so whatever is mounted from the
# card is unmounted here:
#
#   1. sync, then umount;
#   2. if it is busy (the recovery is writing to it), its users are sent
#      SIGTERM, then SIGKILL, and the umount is retried at once: the script
#      in S90zees_recovery restarts the app a second later, and the app does
#      not mount the card by itself;
#   3. if it still will not go, it is remounted read-only.
#
# adbd then reboots the way it always did. Every step is bounded.

log() { echo "adb_reboot_prepare: $*" > /dev/kmsg; }

# umount MNT, retried for up to about a second
try_umount() {
	i=0
	while [ $i -lt 10 ]; do
		umount "$1" 2> /dev/null && return 0
		sleep 0.1
		i=$((i + 1))
	done
	return 1
}

sync

for mnt in $(awk '$1 ~ "^/dev/mmcblk" { print $2 }' /proc/mounts); do
	umount "$mnt" 2> /dev/null && { log "$mnt unmounted"; continue; }
	fuser -k -TERM -m "$mnt" > /dev/null 2>&1
	try_umount "$mnt" && { log "$mnt unmounted (its users stopped)"; continue; }
	fuser -k -KILL -m "$mnt" > /dev/null 2>&1
	try_umount "$mnt" && { log "$mnt unmounted (its users killed)"; continue; }
	mount -o remount,ro "$mnt" 2> /dev/null
	log "$mnt busy: remounted read-only"
done

sync
exit 0
