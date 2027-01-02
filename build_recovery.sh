#!/bin/bash
# Builds Zee's Recovery (kernel2 + rootfs2) for the players, from source:
# the kernel and a Buildroot root fs of its own. Nothing comes from
# HiBy's firmware.
#
#   ./build_recovery.sh                  r1 and r3proii
#   ./build_recovery.sh r3proii          only that player
#   ./build_recovery.sh --no-uboot       do not build U-Boot
#   ./build_recovery.sh --jobs N         parallel jobs (default: CPUs)
#
# output/<model>/
#   kernel2-recovery.xImage        the kernel
#   rootfs2-recovery.squashfs      the recovery's root fs, with Zee's Recovery
#   recovery-hiby_<model>.zip      both of the above
#   u-boot-hiby_<model>.zip        the U-Boot images (from build_uboot.sh)
#
# The steps:
#   1. the kernel, per player: ./build_kernel.sh MODEL (incremental)
#   2. U-Boot, per player: ./build_uboot.sh MODEL (incremental). It is not
#      part of the recovery: "Install fastboot" takes it from the microSD
#      card (copy output/<model>/u-boot-hiby_<model>.zip there).
#   3. the root fs and the app, once for both: ./build_rootfs.sh --recovery
#      (sonix_recovery_defconfig; the app is package/zees-recovery, from
#      recovery/, rebuilt every time)
#   4. the image, per player: ./pack_recovery.sh MODEL
#
# Flashing (Zee's bootloader in fastboot: hold Volume down at power-on), both
# partitions together:
#   fastboot flash kernel2 output/r1/kernel2-recovery.xImage
#   fastboot flash rootfs2 output/r1/rootfs2-recovery.squashfs
#   fastboot reboot recovery
#
# Nothing in this script touches a device.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

UBOOT=1
MODELS=()
while [ $# -gt 0 ]; do
	case "$1" in
	--no-uboot) UBOOT=0 ;;
	--jobs) jobs_arg "$@"; shift ;;
	-h|--help) usage ;;
	*) model_arg "$1" ;;
	esac
	shift
done
[ ${#MODELS[@]} -gt 0 ] || MODELS=("${ALL_MODELS[@]}")
need_tool zip

for MODEL in "${MODELS[@]}"; do
	# a zip from an earlier build must not outlive a failed one
	rm -f "$OUTPUT/$MODEL/recovery-hiby_$MODEL.zip"
	step "[$MODEL] 1/4 kernel"
	"$HERE/build_kernel.sh" --jobs "$JOBS" "$MODEL"
	step "[$MODEL] 2/4 U-Boot"
	if [ $UBOOT = 1 ]; then
		"$HERE/build_uboot.sh" --jobs "$JOBS" "$MODEL"
	else
		echo "skipped (--no-uboot)"
	fi
done

step "3/4 root fs and app"
"$HERE/build_rootfs.sh" --recovery zees-recovery-dirclean
"$HERE/build_rootfs.sh" --recovery

for MODEL in "${MODELS[@]}"; do
	OUT=$OUTPUT/$MODEL
	step "[$MODEL] 4/4 image"
	"$HERE/pack_recovery.sh" "$MODEL"
	zip=$OUT/recovery-hiby_$MODEL.zip
	zip_flat "$zip" "$OUT/kernel2-recovery.xImage" "$OUT/rootfs2-recovery.squashfs"
	echo "  -> output/$MODEL/$(basename "$zip")"
done

echo
echo "##### done. Flash with Zee's bootloader in fastboot (hold Volume down at power-on):"
for MODEL in "${MODELS[@]}"; do
	echo "  fastboot flash kernel2 output/$MODEL/kernel2-recovery.xImage"
	echo "  fastboot flash rootfs2 output/$MODEL/rootfs2-recovery.squashfs"
done
echo "  fastboot reboot recovery"
echo "(or ./flash_recovery.sh [model], which does the same)"
