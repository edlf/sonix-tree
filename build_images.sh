#!/bin/bash
# Builds the kernel and the U-Boot images of the HiBy players into output/:
#
#   ./build_images.sh                    both players: r1 and r3proii
#   ./build_images.sh r1                 only the ones named
#   ./build_images.sh --kernel-only r1   (or --uboot-only)
#   ./build_images.sh --jobs 8 ...       parallel jobs (default: CPUs)
#   ./build_images.sh --system-gcc ...   the kernel with the mips-linux-gnu-gcc
#                                        on the PATH instead of the SDK's
#
# output/<model>/
#   xImage                     the kernel (a uImage, for the kernel partition)
#   System.map, config         its symbol table and configuration
#   modules/                   the kernel's modules (.ko): only the ones this
#                              configuration builds (modules.order)
#   modules.builtin            names of the drivers built into the kernel
#   u-boot-hiby_<model>.bin              SPL + U-Boot, blank partition table
#   u-boot-hiby_<model>-withparts.bin    with the partition table; only for
#                              a player with a partitions/<model>.txt (below)
#   u-boot-hiby_<model>.zip    u-boot-hiby_<model>.bin and -withparts.bin
#   build-<what>.log           the build logs
#
# The kernel is built from kernel/ with its own defconfig
# (hiby_<model>_defconfig), out of tree in build/kernel-<model>, so the source
# stays clean and both players can be built side by side.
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
# Toolchains (the bin/ folder, override with the variables):
#   KERNEL_TOOLCHAIN  the Ingenic SDK's prebuilts/toolchains/mips-gcc720-glibc229
#                     (GCC 7.2), or "system" for the mips-linux-gnu-gcc on the
#                     PATH, which is what --system-gcc sets. Ubuntu's
#                     gcc-mips-linux-gnu (GCC 12) builds it; a kernel built so
#                     has not been run on a player yet. Each toolchain has its
#                     own build folder, build/kernel-<model> for the SDK's and
#                     build/kernel-<model>-system for the other, as kbuild
#                     would not see the compiler change and would mix objects
#   UBOOT_TOOLCHAIN   optional: a folder with mips-linux-gnu-gcc to use; by
#                     default the one on the PATH (Ubuntu's gcc-mips-linux-gnu,
#                     gcc 10, is what the port is built and tested with)
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
KSRC=$HERE/kernel
USRC=$HERE/uboot
BUILD=$HERE/build
OUTPUT=$HERE/output
KERNEL_TOOLCHAIN=${KERNEL_TOOLCHAIN:-$HOME/ingenic-linux-kernel4.4.94-x1600-v6.0-20240606/prebuilts/toolchains/mips-gcc720-glibc229/bin}
UBOOT_TOOLCHAIN=${UBOOT_TOOLCHAIN:-}
ALL_MODELS=(r1 r3proii)

JOBS=$(nproc)
DO_KERNEL=1
DO_UBOOT=1
MODELS=()
while [ $# -gt 0 ]; do
	case "$1" in
	--jobs) JOBS=$2; shift ;;
	--kernel-only) DO_UBOOT=0 ;;
	--uboot-only) DO_KERNEL=0 ;;
	--system-gcc) KERNEL_TOOLCHAIN=system ;;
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
if [ "$DO_KERNEL" = 1 ]; then
	if [ "$KERNEL_TOOLCHAIN" = system ]; then
		KERNEL_GCC=$(command -v mips-linux-gnu-gcc) ||
			die "no mips-linux-gnu-gcc on the PATH (apt install gcc-mips-linux-gnu)"
		# the SDK's, put on the PATH by hand, would build into the wrong folder
		case "$("$KERNEL_GCC" --version | head -1)" in
		*Ingenic*) die "the mips-linux-gnu-gcc on the PATH ($KERNEL_GCC) is the Ingenic SDK's: drop --system-gcc, or take it off the PATH" ;;
		esac
		KERNEL_TOOLCHAIN=$(dirname "$KERNEL_GCC")
		KERNEL_BUILD_SUFFIX=-system
	else
		[ -x "$KERNEL_TOOLCHAIN/mips-linux-gnu-gcc" ] || die "no mips-linux-gnu-gcc in KERNEL_TOOLCHAIN=$KERNEL_TOOLCHAIN"
		KERNEL_BUILD_SUFFIX=
	fi
	[ -f "$KSRC/Makefile" ] || die "no kernel in $KSRC (git submodule update --init?)"
	[ "$(cat "$KSRC/.scmversion" 2>/dev/null)" = "+" ] ||
		die "$KSRC/.scmversion must hold '+' (the vermagic 4.4.94+ the HiBy modules need)"
	[ ! -f "$KSRC/.config" ] || die "$KSRC has a .config: the build is out of tree, run 'make mrproper' there first"
fi
if [ "$DO_UBOOT" = 1 ]; then
	[ -z "$UBOOT_TOOLCHAIN" ] || [ -x "$UBOOT_TOOLCHAIN/mips-linux-gnu-gcc" ] ||
		die "no mips-linux-gnu-gcc in UBOOT_TOOLCHAIN=$UBOOT_TOOLCHAIN"
	[ -n "$UBOOT_TOOLCHAIN" ] || command -v mips-linux-gnu-gcc >/dev/null ||
		die "no mips-linux-gnu-gcc on the PATH (apt install gcc-mips-linux-gnu, or set UBOOT_TOOLCHAIN)"
	[ -f "$USRC/Makefile" ] && [ -d "$USRC/board/hiby/x1600" ] ||
		die "no mainline U-Boot with the HiBy boards in $USRC (git submodule update --init?)"
	[ ! -f "$USRC/.config" ] || die "$USRC has a .config: the build is out of tree, run 'make mrproper' there first"
	command -v zip >/dev/null || die "zip is needed"
fi

# --- kernel -------------------------------------------------------------------
build_kernel() {
	local model=$1 out=$OUTPUT/$1 obj=$BUILD/kernel-$1$KERNEL_BUILD_SUFFIX
	local log=$out/build-kernel.log
	local mk=(make -C "$KSRC" O="$obj" ARCH=mips CROSS_COMPILE=mips-linux-gnu- "HOSTCC=gcc -fcommon")
	echo "[$model] kernel, $("$KERNEL_TOOLCHAIN/mips-linux-gnu-gcc" --version | head -1)"
	[ -f "$KSRC/arch/mips/configs/hiby_${model}_defconfig" ] || die "no hiby_${model}_defconfig in the kernel"
	mkdir -p "$obj" "$out"
	: >"$log"
	(
		export PATH=$KERNEL_TOOLCHAIN:$PATH
		logged "$log" "${mk[@]}" "hiby_${model}_defconfig"
		logged "$log" "${mk[@]}" -j"$JOBS" xImage modules
	)
	cp "$obj/arch/mips/boot/compressed/xImage" "$out/xImage"
	cp "$obj/System.map" "$out/System.map"
	cp "$obj/.config" "$out/config"

	# The modules of this configuration are the ones in modules.order. A .ko
	# left in the build folder by an earlier configuration (a module since
	# built in, or turned off) is not one of them: it is deleted, so that
	# nothing picks it up by mistake.
	local order=$obj/modules.order want
	[ -f "$order" ] || die "[$model] no modules.order in $obj"
	want=$(sed 's|^kernel/||' "$order")
	local ko rel
	while IFS= read -r ko; do
		rel=${ko#"$obj"/}
		grep -qxF "$rel" <<<"$want" || { echo "  stale, deleted: $rel"; rm -f "$ko"; }
	done < <(find "$obj" -name '*.ko')

	# output/<model>/modules/ gets exactly those; say which ones went away
	local before=
	[ -d "$out/modules" ] && before=$(ls "$out/modules")
	rm -rf "$out/modules" && mkdir -p "$out/modules"
	for rel in $want; do cp "$obj/$rel" "$out/modules/"; done
	local gone
	gone=$(comm -23 <(echo "$before" | grep . | sort) <(ls "$out/modules" | sort) | tr '\n' ' ')
	[ -z "$gone" ] || echo "  no longer modules (removed from output/$model/modules): $gone"

	# what is built in, by module name, for whoever installs the modules: a
	# stock .ko of the same name must not be loaded on top of it
	sed 's|.*/||; s|\.ko$||' "$obj/modules.builtin" | sort >"$out/modules.builtin"

	local vermagic=
	if ls "$out"/modules/*.ko >/dev/null 2>&1; then
		vermagic=$(strings -a "$out"/modules/*.ko | sed -n 's/^vermagic=//p' | sort -u)
		[ "$(echo "$vermagic" | wc -l)" = 1 ] && [[ "$vermagic" == "4.4.94+ "* ]] ||
			die "[$model] unexpected module vermagic: $vermagic"
	fi
	echo "  xImage $(stat -c %s "$out/xImage") bytes, $(ls "$out/modules" | wc -l) modules${vermagic:+, vermagic $vermagic}"
}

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
	if [ "$DO_KERNEL" = 1 ]; then build_kernel "$model"; fi
	if [ "$DO_UBOOT" = 1 ]; then
		# a zip from an earlier build must not outlive a failed one
		rm -f "$OUTPUT/$model/u-boot-hiby_$model.zip"
		build_uboot "$model"
		zip_uboot "$model"
	fi
done
echo "done: $OUTPUT"
