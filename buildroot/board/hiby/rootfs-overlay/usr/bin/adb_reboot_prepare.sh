#!/bin/sh
#
# Run by adbd before "adb reboot [bootloader|recovery|...]" restarts the
# device (board/hiby/patches/android-tools/0101): adbd reboots with the raw
# syscall, so init's shutdown (rcK, umount -a) never runs, and the player
# would be cut off with its databases open on a mounted card.
#
#   1. sonix_launch is killed first: it reboots the device (through init) as
#      soon as the player exits, and nothing else may restart the player.
#   2. The player is asked to stop with SIGINT: it leaves its main loop and
#      does what the power menu's Restart does (databases closed, card
#      unmounted, sync). SIGKILL if it has not gone in PLAYER_WAIT seconds.
#   3. Whatever is still mounted from the card is unmounted: its other users
#      are sent SIGTERM, then SIGKILL; if it still will not go, it is
#      remounted read-only.
#
# adbd then reboots the way it always did. Every step is bounded, so a stuck
# step only makes the reboot slower.

PLAYER_WAIT=20

log() { echo "adb_reboot_prepare: $*" > /dev/kmsg; }

wait_gone() { # NAME SECONDS
	i=0
	while pidof "$1" > /dev/null && [ $i -lt $(($2 * 10)) ]; do
		sleep 0.1
		i=$((i + 1))
	done
	! pidof "$1" > /dev/null
}

killall -KILL sonix_launch 2> /dev/null

if pidof sonix_player > /dev/null; then
	killall -INT sonix_player
	if wait_gone sonix_player $PLAYER_WAIT; then
		log "player stopped"
	else
		log "player did not stop in ${PLAYER_WAIT} s: killed"
		killall -KILL sonix_player
		wait_gone sonix_player 2
	fi
fi

sync

for mnt in $(awk '$2 ~ "^/mnt/sd_" { print $2 }' /proc/mounts); do
	umount "$mnt" 2> /dev/null && { log "$mnt unmounted"; continue; }
	fuser -k -TERM -m "$mnt" > /dev/null 2>&1
	sleep 1
	umount "$mnt" 2> /dev/null && { log "$mnt unmounted"; continue; }
	fuser -k -KILL -m "$mnt" > /dev/null 2>&1
	sleep 0.5
	umount "$mnt" 2> /dev/null && { log "$mnt unmounted"; continue; }
	mount -o remount,ro "$mnt" 2> /dev/null
	log "$mnt busy: remounted read-only"
done

sync
exit 0
