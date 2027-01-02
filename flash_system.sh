#!/bin/bash
# Flashes the Sonix system (kernel + rootfs) with fastboot, from what
# ./pack_firmware.sh left in output/<model>/:
#
#   ./flash_system.sh                 r1
#   ./flash_system.sh r3proii
#   ./flash_system.sh --erase-ota     also erase the ota partition, so the
#                                     next boot is the system even if the boot
#                                     record says recovery (this also clears a
#                                     fastboot request and the boot logo choice)
#   ./flash_system.sh --no-reboot     stay in fastboot afterwards
#
#   output/<model>/kernel-system.xImage   -> kernel
#   output/<model>/rootfs-system.squashfs -> rootfs
#
# The two come out of the same .upt, so the modules in the root fs are that
# kernel's: flash them together. The player has to be in the fastboot of Zee's
# bootloader (hold Volume down at power-on, or "Reboot to fastboot" in the
# recovery's Advanced menu). Zee's fastboot checks each image before writing
# it (uImage header for the kernel).
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

MODEL=r1
ERASE_OTA=0
REBOOT=1
while [ $# -gt 0 ]; do
	case "$1" in
	--erase-ota) ERASE_OTA=1 ;;
	--no-reboot) REBOOT=0 ;;
	-h|--help) usage ;;
	*) model_arg "$1"; MODEL=$1 ;;
	esac
	shift
done

KERNEL=$OUTPUT/$MODEL/kernel-system.xImage
ROOTFS=$OUTPUT/$MODEL/rootfs-system.squashfs
need_file "$KERNEL" "./pack_firmware.sh"
need_file "$ROOTFS" "./pack_firmware.sh"
fastboot_player "$MODEL"

task "flashing the $MODEL system"
flash kernel "$KERNEL"
flash rootfs "$ROOTFS"
if [ $ERASE_OTA = 1 ]; then
	fastboot erase ota
fi
if [ $REBOOT = 1 ]; then
	fastboot reboot
	[ $ERASE_OTA = 1 ] || info "note: if the boot record says recovery (ota:kernel2) the player starts the recovery; --erase-ota avoids that"
fi
info "done"
