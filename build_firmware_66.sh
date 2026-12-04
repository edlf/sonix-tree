#!/bin/bash
# Builds the Sonix Player firmware images (.upt) with the 6.6 kernel, from
# scratch, for every player with a stock firmware in original_firmware/:
#
#   ./build_firmware_66.sh                      everything below, in order
#   ./build_firmware_66.sh --with-uboot         U-Boot too (step 2)
#   ./build_firmware_66.sh --skip-kernel        reuse the 6.6 kernels in
#                                               output/<model>/kernel-6.6/
#   ./build_firmware_66.sh --strip-debug-tools  passed on to pack_firmware_66.sh
#   ./build_firmware_66.sh --jobs 8             parallel jobs (default: CPUs)
#
# 1. extract_firmware.sh       the stock root fs of each .upt, into
#                              extracted_assets/<model>/rootfs/
# 2. build_images_66.sh <models>
#                              the 6.6 kernel, its modules and its
#                              module_driver/, into output/<model>/kernel-6.6/,
#                              with the system GCC (mips-linux-gnu-gcc); with
#                              --with-uboot also U-Boot, into output/<model>/
# 3. make target               sonix_player, sonix_launch and sonix_logo, in
#                              sonix-player/sonix-player, with its Rockbox
#                              toolchain (the first run also builds it and its
#                              libraries). Not the system GCC: that links
#                              against its own glibc 2.39, and the players have
#                              glibc 2.22
# 4. pack_firmware_66.sh <models>
#                              output/<model>/kernel-6.6/<model>.upt, plus
#                              kernel-system.xImage and rootfs-system.squashfs
#
# Each step stops the script if it fails. The players are the ones that have
# an original_firmware/<model>(...).upt; the others are left out. The 4.4 build
# (build_firmware.sh) and its output are not touched.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ALL_MODELS=(r1 r3proii)

die() { echo "error: $*" >&2; exit 1; }
step() { echo; echo "##### $*"; }

JOBS=$(nproc)
SKIP_KERNEL=0
KERNEL_ARGS=()
PACK_ARGS=()
while [ $# -gt 0 ]; do
	case "$1" in
	--skip-kernel) SKIP_KERNEL=1 ;;
	--with-uboot) KERNEL_ARGS+=("$1") ;;
	--strip-debug-tools) PACK_ARGS+=("$1") ;;
	--jobs) [ $# -ge 2 ] || die "--jobs needs a number"; JOBS=$2; shift ;;
	-h|--help) sed -n '2,/^set -euo pipefail/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	*) die "unknown option: $1 (see --help)" ;;
	esac
	shift
done
[ "$SKIP_KERNEL" = 0 ] || [ ${#KERNEL_ARGS[@]} -eq 0 ] ||
	die "--with-uboot builds in step 2, which --skip-kernel skips"

# the players with a stock firmware to start from
MODELS=()
for model in "${ALL_MODELS[@]}"; do
	shopt -s nullglob
	stock=("$HERE/original_firmware/$model("*").upt" "$HERE/original_firmware/$model.upt")
	shopt -u nullglob
	if [ ${#stock[@]} -gt 0 ]; then
		MODELS+=("$model")
	else
		echo "[$model] no original_firmware/$model(...).upt: left out"
	fi
done
[ ${#MODELS[@]} -gt 0 ] || die "no stock firmware in original_firmware/"
echo "players: ${MODELS[*]}"

step "1/4 extracting the stock firmware"
"$HERE/extract_firmware.sh"

step "2/4 building the 6.6 kernel"
if [ "$SKIP_KERNEL" = 1 ]; then
	for model in "${MODELS[@]}"; do
		[ -f "$HERE/output/$model/kernel-6.6/xImage" ] &&
			[ -f "$HERE/output/$model/kernel-6.6/module_driver/driver_default_init_script.sh" ] ||
			die "[$model] --skip-kernel, but there is no 6.6 kernel in output/$model/kernel-6.6/"
	done
	echo "skipped (--skip-kernel): using the kernels in output/<model>/kernel-6.6/"
else
	"$HERE/build_images_66.sh" --jobs "$JOBS" ${KERNEL_ARGS[@]+"${KERNEL_ARGS[@]}"} "${MODELS[@]}"
fi

step "3/4 building sonix-player"
[ -f "$HERE/sonix-player/sonix-player/Makefile" ] ||
	die "no sonix-player/sonix-player/Makefile (git submodule update --init?)"
make -C "$HERE/sonix-player/sonix-player" -j"$JOBS" target

step "4/4 packing the firmware"
"$HERE/pack_firmware_66.sh" ${PACK_ARGS[@]+"${PACK_ARGS[@]}"} "${MODELS[@]}"

echo
for model in "${MODELS[@]}"; do
	echo "done: output/$model/kernel-6.6/$model.upt"
done
