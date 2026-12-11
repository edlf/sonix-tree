#!/bin/bash
# Builds the 6.18 kernel of the HiBy players, and the module_driver/ folder
# that goes with it, into output/<model>/:
#
#   ./build_kernel.sh                    both players: r1 and r3proii
#   ./build_kernel.sh r1                 only the ones named
#   ./build_kernel.sh --jobs 8 ...       parallel jobs (default: CPUs)
#   ./build_kernel.sh --with-uboot       U-Boot too, through ./build_uboot.sh
#   ./build_kernel.sh --battery-4v2      for a 4.20 V battery: never charged
#                                        above 4.20 V (hiby_<model>-battery-
#                                        4v2.dts, CONFIG_DT_HIBY_BATTERY_4V2);
#                                        a 4.40 V battery's cap at 4.20 V is
#                                        the player's setting instead
#
# output/<model>/
#   xImage                     the kernel (a uImage, for the kernel or kernel2
#                              partition), the device tree built in
#   System.map, config         its symbol table and configuration
#   modules/                   the kernel's modules (.ko): only the ones this
#                              configuration builds (modules.order)
#   modules.builtin            names of the drivers built into the kernel
#   module_driver/             the root fs's /module_driver for this kernel:
#                              its scripts (kernel/module_drivers/
#                              userspace/common/module_driver/, then
#                              userspace/<model>/module_driver/) and its
#                              modules, less those in NOT_SHIPPED. It
#                              replaces the stock folder whole: the stock
#                              (4.4) modules cannot load on 6.18
#   build-kernel.log           the build log
#
# The kernel is built from kernel/ with hiby_<model>_defconfig, out of
# tree in build/kernel-<model>, so the source stays clean. Packing a
# firmware with this kernel is pack_firmware.sh's.
#
# Toolchain: the bin/ folder in KERNEL_TOOLCHAIN, else mips-linux-gnu-gcc
# on the PATH, else the GCC that Buildroot builds for the root fs (see
# mips_toolchain.sh). Not the Ingenic SDK's GCC 7.2.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
KSRC=$HERE/kernel

# Modules built but left out of module_driver/, so not in the root fs: in
# output/<model>/modules/ only, to copy to the player by hand. i2c-dev gives
# user space the raw I2C buses (/dev/i2c-N); nothing on the player needs it.
NOT_SHIPPED=(i2c-dev.ko)
BUILD=$HERE/build
OUTPUT=$HERE/output
KERNEL_TOOLCHAIN=${KERNEL_TOOLCHAIN:-}
ALL_MODELS=(r1 r3proii)

JOBS=$(nproc)
WITH_UBOOT=0
BATTERY_4V2=0
MODELS=()
while [ $# -gt 0 ]; do
	case "$1" in
	--jobs) [ $# -ge 2 ] || { echo "--jobs needs a number" >&2; exit 2; }; JOBS=$2; shift ;;
	--with-uboot) WITH_UBOOT=1 ;;
	--battery-4v2) BATTERY_4V2=1 ;;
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
. "$HERE/mips_toolchain.sh"
mips_toolchain KERNEL_TOOLCHAIN
[ -f "$KSRC/Makefile" ] && [ -d "$KSRC/module_drivers" ] || die "no Sonix kernel in $KSRC"
# The kernel/ branch says which: sonix-6.18, sonix-7.3, ...
KVER=$(sed -n 's/^VERSION = //p; s/^PATCHLEVEL = //p' "$KSRC/Makefile" | paste -sd.)
[[ "$KVER" =~ ^[0-9]+\.[0-9]+$ ]] || die "no kernel version in $KSRC/Makefile"
[ ! -f "$KSRC/.config" ] || die "$KSRC has a .config: the build is out of tree, run 'make mrproper' there first"
command -v strings >/dev/null || die "strings (binutils) is needed"

# The largest xImage the kernel partition takes: its size in
# partitions/<model>.txt less the blocks kept for bad ones
# (partitions/max_image_size.sh).
kernel_partition_size() {
	[ -f "$HERE/partitions/$1.txt" ] || return 0
	"$HERE/partitions/max_image_size.sh" "$1" kernel
}

# --- kernel -------------------------------------------------------------------
build_kernel() {
	local model=$1 out=$OUTPUT/$1 obj=$BUILD/kernel-$1
	local log=$out/build-kernel.log
	local mk=(make -C "$KSRC" O="$obj" ARCH=mips CROSS_COMPILE="$CROSS")
	local common=$KSRC/module_drivers/userspace/common/module_driver
	local userspace=$KSRC/module_drivers/userspace/$model/module_driver
	echo "[$model] kernel $KVER, $("$GCC" --version | head -1)"
	[ -f "$KSRC/arch/mips/configs/hiby_${model}_defconfig" ] || die "no hiby_${model}_defconfig in kernel/"
	[ -f "$userspace/driver_default_init_script.sh" ] ||
		die "no $userspace/driver_default_init_script.sh"
	mkdir -p "$obj" "$out"
	: >"$log"
	logged "$log" "${mk[@]}" "hiby_${model}_defconfig"
	if [ "$BATTERY_4V2" = 1 ]; then
		echo "  for a 4.20 V battery (hiby_${model}-battery-4v2.dts)"
		logged "$log" "$KSRC/scripts/config" --file "$obj/.config" -e DT_HIBY_BATTERY_4V2
		logged "$log" "${mk[@]}" olddefconfig
	fi
	logged "$log" "${mk[@]}" -j"$JOBS" xImage modules

	local ximage=$obj/arch/mips/boot/zcompressed/xImage
	[ -f "$ximage" ] || die "[$model] no $ximage"
	[ "$(head -c 4 "$ximage" | od -An -tx1 | tr -d ' \n')" = 27051956 ] ||
		die "[$model] $ximage is not a uImage"
	local size max
	size=$(stat -c %s "$ximage")
	max=$(kernel_partition_size "$model")
	[ -z "$max" ] || [ "$size" -le "$max" ] ||
		die "[$model] the xImage is $size bytes, more than the $max the kernel partition takes (partitions/max_image_size.sh)"
	cp "$ximage" "$out/xImage"
	cp "$obj/System.map" "$out/System.map"
	cp "$obj/.config" "$out/config"

	# The modules of this configuration are the ones in modules.order. A .ko
	# left in the build folder by an earlier configuration (a module since
	# built in, or turned off) is not one of them: it is deleted, so that
	# nothing picks it up by mistake.
	local order=$obj/modules.order want ko rel
	[ -f "$order" ] || die "[$model] no modules.order in $obj"
	want=$(sed 's|^kernel/||; s|\.o$|.ko|' "$order")
	while IFS= read -r ko; do
		rel=${ko#"$obj"/}
		grep -qxF "$rel" <<<"$want" || { echo "  stale, deleted: $rel"; rm -f "$ko"; }
	done < <(find "$obj" -name '*.ko')

	rm -rf "$out/modules" && mkdir -p "$out/modules"
	for rel in $want; do cp "$obj/$rel" "$out/modules/"; done

	# what is built in, by module name
	sed 's|.*/||; s|\.ko$||' "$obj/modules.builtin" | sort >"$out/modules.builtin"

	local vermagic=
	if ls "$out"/modules/*.ko >/dev/null 2>&1; then
		vermagic=$(strings -a "$out"/modules/*.ko | sed -n 's/^vermagic=//p' | sort -u)
		[ "$(echo "$vermagic" | wc -l)" = 1 ] && [[ "$vermagic" == "$KVER."* ]] ||
			die "[$model] unexpected module vermagic: $vermagic"
	fi

	# /module_driver for this kernel: the scripts, then the modules
	rm -rf "$out/module_driver" && mkdir -p "$out/module_driver"
	cp "$common"/* "$userspace"/* "$out/module_driver/"
	chmod 755 "$out/module_driver"/*.sh
	for ko in "$out"/modules/*.ko; do
		[ -e "$ko" ] || continue
		[[ " ${NOT_SHIPPED[*]} " == *" ${ko##*/} "* ]] || cp "$ko" "$out/module_driver/"
	done

	echo "  xImage $size bytes${max:+ of $max}, $(ls "$out/modules" | wc -l) modules${vermagic:+, vermagic $vermagic}"
	echo "  module_driver/: $(ls "$out/module_driver" | tr '\n' ' ')"
}

for model in "${MODELS[@]}"; do
	build_kernel "$model"
done
if [ "$WITH_UBOOT" = 1 ]; then
	"$HERE/build_uboot.sh" --jobs "$JOBS" "${MODELS[@]}"
fi
echo "done: $(for m in "${MODELS[@]}"; do printf 'output/%s ' "$m"; done)"
