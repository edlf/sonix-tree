#!/bin/bash
# Builds the U-Boot images of the HiBy players into output/:
#
#   ./build_uboot.sh                    both players: r1 and r3proii
#   ./build_uboot.sh r1                 only the ones named
#   ./build_uboot.sh --jobs 8 ...       parallel jobs (default: CPUs)
#
# output/<model>/
#   u-boot-hiby_<model>.bin              SPL + U-Boot, blank partition table
#   u-boot-hiby_<model>-withparts.bin    with the partition table; only for
#                              a player with a partitions/<model>.txt (below)
#   u-boot-hiby_<model>.zip    u-boot-hiby_<model>.bin and -withparts.bin
#   build-uboot.log            the build log
#
# U-Boot (mainline, uboot/) is built out of tree with its own defconfig
# (hiby_<model>_defconfig) in build/uboot-mainline-<model>: the SPL
# (spl/u-boot-spl.bin, which must end before the partition table at 0x5800)
# and U-Boot proper (u-boot.bin, at 0x6800, where the SPL loads it from) make
# up the image:
#
#   0x0000  the SPL, padded with 0xff
#   0x5800  the partition table: blank (0xff), or partitions/<model>.txt's
#   0x6800  U-Boot proper, at most 0x79800 bytes (the 512 KiB partition)
#
# The -withparts images get the partition table at 0x5800-0x5bff, generated
# by partitions/mkparttable.py from partitions/<model>.txt. A player without
# such a file gets no -withparts images.
#
# Toolchain: the mips-linux-gnu-gcc on the PATH (Ubuntu's gcc-mips-linux-gnu
# is what the port is built and tested with), or the bin/ folder in
# UBOOT_TOOLCHAIN.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
USRC=$HERE/uboot
BUILD=$HERE/build
OUTPUT=$HERE/output
UBOOT_TOOLCHAIN=${UBOOT_TOOLCHAIN:-}
ALL_MODELS=(r1 r3proii)

JOBS=$(nproc)
MODELS=()
while [ $# -gt 0 ]; do
	case "$1" in
	--jobs) JOBS=$2; shift ;;
	-h|--help) sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	r1|r3proii) MODELS+=("$1") ;;
	*) echo "unknown argument: $1 (models: ${ALL_MODELS[*]})" >&2; exit 2 ;;
	esac
	shift
done
[ ${#MODELS[@]} -gt 0 ] || MODELS=("${ALL_MODELS[@]}")

die() { echo "error: $*" >&2; exit 1; }
# runs a command with its output in a log; on failure shows the end of it
logged() {
	local log=$1; shift
	if ! "$@" >>"$log" 2>&1; then
		echo "  failed, the end of $log:" >&2
		tail -25 "$log" >&2
		return 1
	fi
}

# --- checks -------------------------------------------------------------------
[ -z "$UBOOT_TOOLCHAIN" ] || [ -x "$UBOOT_TOOLCHAIN/mips-linux-gnu-gcc" ] ||
	die "no mips-linux-gnu-gcc in UBOOT_TOOLCHAIN=$UBOOT_TOOLCHAIN"
[ -n "$UBOOT_TOOLCHAIN" ] || command -v mips-linux-gnu-gcc >/dev/null ||
	die "no mips-linux-gnu-gcc on the PATH (apt install gcc-mips-linux-gnu, or set UBOOT_TOOLCHAIN)"
[ -f "$USRC/Makefile" ] && [ -d "$USRC/board/hiby/x1600" ] ||
	die "no mainline U-Boot with the HiBy boards in $USRC (git submodule update --init?)"
[ ! -f "$USRC/.config" ] || die "$USRC has a .config: the build is out of tree, run 'make mrproper' there first"
command -v zip >/dev/null || die "zip is needed"

# --- U-Boot -------------------------------------------------------------------
SPL_MAX=$((0x5800))		# the partition table from there
TABLE_OFF=$((0x5800))
TABLE_SIZE=$((0x400))
UBOOT_OFF=$((0x6800))		# where the SPL loads U-Boot proper from
PART_SIZE=$((0x80000))		# the uboot partition

# pad FILE to SIZE bytes with 0xff
pad_ff() {
	local file=$1 size=$2 have
	have=$(stat -c %s "$file")
	[ "$have" -le "$size" ] || die "$file is $have bytes, more than $size"
	head -c $((size - have)) /dev/zero | tr '\0' '\377' >>"$file"
}

build_uboot() {
	local model=$1 out=$OUTPUT/$1
	local obj=$BUILD/uboot-mainline-$model
	local log=$out/build-uboot.log
	local defconfig=hiby_${model}_defconfig
	local image=$out/u-boot-hiby_$model.bin
	local mk=(make -C "$USRC" O="$obj" CROSS_COMPILE=mips-linux-gnu-)
	echo "[$model] U-Boot"
	[ -f "$USRC/configs/$defconfig" ] || die "no $defconfig in uboot/configs"
	mkdir -p "$obj" "$out"
	: >"$log"
	(
		[ -z "$UBOOT_TOOLCHAIN" ] || export PATH=$UBOOT_TOOLCHAIN:$PATH
		logged "$log" "${mk[@]}" "$defconfig"
		logged "$log" "${mk[@]}" -j"$JOBS" all
	)

	local spl=$obj/spl/u-boot-spl.bin proper=$obj/u-boot.bin
	[ -f "$spl" ] || die "[$model] no $spl: $defconfig must build the SPL (CONFIG_SPL)"
	[ -f "$proper" ] || die "[$model] no $proper"
	[ "$(head -c 8 "$spl" | od -An -tx1 | tr -d ' \n')" = 060504030255aa55 ] ||
		die "[$model] $spl does not start with the boot ROM header"
	local spl_size proper_size
	spl_size=$(stat -c %s "$spl")
	proper_size=$(stat -c %s "$proper")
	[ "$spl_size" -le "$SPL_MAX" ] ||
		die "[$model] the SPL is $spl_size bytes, past the partition table at 0x5800"
	[ "$proper_size" -le $((PART_SIZE - UBOOT_OFF)) ] ||
		die "[$model] u-boot.bin is $proper_size bytes, more than the $((PART_SIZE - UBOOT_OFF)) after 0x6800"

	# SPL, a blank table area (0xff), U-Boot proper at 0x6800
	cp "$spl" "$image"
	pad_ff "$image" "$UBOOT_OFF"
	cat "$proper" >>"$image"
	local size
	size=$(stat -c %s "$image")
	echo "  $(basename "$image"): $size bytes (SPL $spl_size, U-Boot $proper_size of $((PART_SIZE - UBOOT_OFF)))"

	# the -withparts copy, with the table generated from partitions/<model>.txt
	local txt=$HERE/partitions/$model.txt
	if [ ! -f "$txt" ]; then
		echo "  no partitions/$model.txt: no -withparts image"
		return
	fi
	local table=$BUILD/parttable-$model.bin
	python3 "$HERE/partitions/mkparttable.py" "$txt" "$table"
	[ "$(stat -c %s "$table")" = "$TABLE_SIZE" ] || die "[$model] $table is not $TABLE_SIZE bytes"
	local wp=$out/u-boot-hiby_$model-withparts.bin
	cp "$image" "$wp"
	dd if="$table" of="$wp" bs=1 seek="$TABLE_OFF" conv=notrunc 2>/dev/null
	echo "  $(basename "$wp"): partition table from partitions/$model.txt"
}

# zip_uboot MODEL: the two U-Boot images in one zip, side by side
zip_uboot() {
	local model=$1 out=$OUTPUT/$1
	local zip=$out/u-boot-hiby_$model.zip
	local files=("$out/u-boot-hiby_$model.bin")

	[ -f "$out/u-boot-hiby_$model-withparts.bin" ] &&
		files+=("$out/u-boot-hiby_$model-withparts.bin")
	rm -f "$zip"
	zip -q -j -X "$zip" "${files[@]}"
	echo "  $(basename "$zip"): $(cd "$out" && basename -a "${files[@]}" | tr '\n' ' ')"
}

for model in "${MODELS[@]}"; do
	# a zip from an earlier build must not outlive a failed one
	rm -f "$OUTPUT/$model/u-boot-hiby_$model.zip"
	build_uboot "$model"
	zip_uboot "$model"
done
echo "done: $OUTPUT"
