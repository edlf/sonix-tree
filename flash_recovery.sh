#!/bin/bash
# Flashes Zee's Recovery (kernel2 + rootfs2) with fastboot, from what
# ./build_recovery.sh (or ./pack_recovery.sh) left in output/<model>/:
#
#   ./flash_recovery.sh               r1, then starts the recovery once
#   ./flash_recovery.sh r3proii
#   ./flash_recovery.sh --no-reboot   stay in fastboot afterwards
#
#   output/<model>/kernel2-recovery.xImage   -> kernel2
#   output/<model>/rootfs2-recovery.squashfs -> rootfs2
#
# Always both: the root fs is made for that kernel, not HiBy's. The
# player has to be in the fastboot of Zee's bootloader
# (hold Volume down at power-on, or "Reboot to fastboot" in the recovery).
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

MODEL=r1
REBOOT=1
while [ $# -gt 0 ]; do
	case "$1" in
	--no-reboot) REBOOT=0 ;;
	-h|--help) usage ;;
	*) model_arg "$1"; MODEL=$1 ;;
	esac
	shift
done

KERNEL=$OUTPUT/$MODEL/kernel2-recovery.xImage
ROOTFS=$OUTPUT/$MODEL/rootfs2-recovery.squashfs
need_file "$KERNEL" "./build_recovery.sh $MODEL"
need_file "$ROOTFS" "./build_recovery.sh $MODEL"
fastboot_player "$MODEL"

task "flashing the $MODEL recovery"
flash kernel2 "$KERNEL"
flash rootfs2 "$ROOTFS"
if [ $REBOOT = 1 ]; then
	fastboot reboot recovery
fi
info "done"
