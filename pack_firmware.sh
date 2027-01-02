#!/bin/bash
# Packs the Sonix Player firmware (.upt) with the kernel, from what
# build_kernel.sh left in output/<model>/:
#
#   ./build_kernel.sh                   (first)
#   ./build_rootfs.sh                   (first)
#   ./pack_firmware.sh                  both players: r1 and r3proii
#   ./pack_firmware.sh r1               only the ones named
#   ./pack_firmware.sh --dev [...]      the developer build, from
#                                       build_dev_firmware.sh (see there)
#
# The root fs is output/rootfs/rootfs.tar, from ./build_rootfs.sh (Buildroot).
# The packer copies onto it the few files of the stock firmware that are
# HiBy's and have no source (its STOCK_FILES: the radios' firmware and nvram
# files; and the R3 Pro II's HBC3000 configuration, read out of the stock
# sa_sound_hbc3000.ko); nothing else of the stock firmware goes into the image.
#
# sonix_player, sonix_launch and sonix_logo come with the root fs: Buildroot
# builds them (buildroot/package/sonix-player) and they are taken out of
# rootfs.tar for the packer.
#
# output/<model>/
#   <model>.upt                the firmware
#   kernel-system.xImage,      the system's kernel and root fs as plain
#   rootfs-system.squashfs     images, taken back out of that .upt (what
#                              flash_system.sh flashes)
#   with --dev: <model>-dev.upt, kernel-system-dev.xImage and
#   rootfs-system-dev.squashfs, from output/rootfs-dev/rootfs.tar, with
#   i2c-dev.ko (output/<model>/modules/) in module_driver/ and loaded at boot
#
# The packer is sonix-player/sonix-packer/sonix_firmware_packer.sh, run
# unchanged from a copy of its folder in build/pack/. What it is given:
#
#   kernel/xImage-<DIR>        output/<model>/xImage
#   assets/<DIR>/module_driver/
#                              output/<model>/module_driver/: the
#                              kernel modules and their scripts
#   <model>_original.upt       original_firmware/<model>(...).upt, as it is
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

PACKER_SRC=$HERE/sonix-player/sonix-packer
STAGE=$BUILD/pack
# the players' folder names in the packer
declare -A PACKER_DIR=([r1]=R1 [r3proii]=R3PII)

MODELS=()
DEV=0
while [ $# -gt 0 ]; do
	case "$1" in
	-h|--help) usage ;;
	--dev) DEV=1 ;;
	*) model_arg "$1" ;;
	esac
	shift
done
# without a stock firmware a player that was named is an error, the others are
# left out
NAMED=1
[ ${#MODELS[@]} -gt 0 ] || { MODELS=("${ALL_MODELS[@]}"); NAMED=0; }

[ -f "$PACKER_SRC/sonix_firmware_packer.sh" ] || die "no packer in $PACKER_SRC"
PLAYER_BINS=(sonix_player sonix_launch sonix_logo)
if [ $DEV = 1 ]; then
	ROOTFS_NAME=output/rootfs-dev/rootfs.tar
	SUFFIX=-dev
	# built, but left out of module_driver/ by build_kernel.sh (NOT_SHIPPED)
	DEV_MODULES=(i2c-dev.ko)
else
	ROOTFS_NAME=output/rootfs/rootfs.tar
	SUFFIX=
	DEV_MODULES=()
fi
BASE_ROOTFS=$HERE/$ROOTFS_NAME
[ -f "$BASE_ROOTFS" ] || die "no $ROOTFS_NAME: run ./build_rootfs.sh, or ./build_dev_firmware.sh for --dev"
for f in "${PLAYER_BINS[@]}"; do
	tar -tf "$BASE_ROOTFS" "./usr/bin/$f" >/dev/null 2>&1 ||
		die "$ROOTFS_NAME has no usr/bin/$f: rebuild it with ./build_rootfs.sh (BR2_PACKAGE_SONIX_PLAYER)"
done
need_tool rsync
need_tool 7z

echo "=== staging the packer in build/pack"
mkdir -p "$STAGE"
# the packer's own folder, minus anything a previous run left behind
rsync -a --delete --exclude=temp/ --exclude=squashfs-root/ --exclude='*.upt' \
	--exclude=rootfs_original.squashfs --exclude='extract-*/' "$PACKER_SRC/" "$STAGE/"
# the packer runs ../tools/check-release-version.py, from beside its own folder
mkdir -p "$STAGE/../tools"
cp "$PACKER_SRC/../tools/check-release-version.py" "$STAGE/../tools/"
tar -xf "$BASE_ROOTFS" -C "$STAGE" --strip-components=3 "${PLAYER_BINS[@]/#/./usr/bin/}"
echo "player: from $ROOTFS_NAME"
# Only the models packed here get a stock firmware and a kernel (left from an
# earlier run, they would make the packer build a model not asked for).
find "$STAGE" -maxdepth 1 -name '*.upt' -delete
rm -f "$STAGE"/kernel/*
mkdir -p "$STAGE/kernel"

packed=()
for model in "${MODELS[@]}"; do
	dir=${PACKER_DIR[$model]}
	kdir=$OUTPUT/$model
	if ! stock=$(stock_firmware "$model"); then
		echo "[$model] no original_firmware/$model(...).upt: skipped"
		[ $NAMED = 0 ] || die "[$model] cannot be packed without its stock firmware"
		continue
	fi
	has_kernel "$model" ||
		die "[$model] no kernel in output/$model: run ./build_kernel.sh $model"
	echo "[$model] stock firmware: $(basename "$stock")"
	cp "$stock" "$STAGE/${model}_original.upt"
	cp "$kdir/xImage" "$STAGE/kernel/xImage-$dir"

	md=$STAGE/assets/$dir/module_driver
	rm -rf "$md" && mkdir -p "$md"
	cp -a "$kdir/module_driver/." "$md/"
	for ko in ${DEV_MODULES[@]+"${DEV_MODULES[@]}"}; do
		[ -f "$kdir/modules/$ko" ] || die "[$model] no output/$model/modules/$ko: run ./build_kernel.sh $model"
		cp "$kdir/modules/$ko" "$md/"
		printf '\n# developer build (pack_firmware.sh --dev)\ninsmod %s\n' "$ko" >>"$md/driver_default_init_script.sh"
	done
	echo "[$model] kernel output/$model/xImage, module_driver/: $(ls "$md" | tr '\n' ' ')"
	packed+=("$model")
done
[ ${#packed[@]} -gt 0 ] || die "nothing to pack: no stock firmware in original_firmware/"

# The largest kernel and root fs, for the packer: the smallest of the packed
# players' partitions, less the blocks kept for bad ones.
KERNEL_MAX= ROOTFS_MAX=
for model in "${packed[@]}"; do
	k=$("$HERE/partitions/max_image_size.sh" "$model" kernel)
	r=$("$HERE/partitions/max_image_size.sh" "$model" rootfs)
	[ -n "$KERNEL_MAX" ] && [ "$KERNEL_MAX" -le "$k" ] || KERNEL_MAX=$k
	[ -n "$ROOTFS_MAX" ] && [ "$ROOTFS_MAX" -le "$r" ] || ROOTFS_MAX=$r
done
export KERNEL_MAX ROOTFS_MAX
echo "=== limits: kernel $KERNEL_MAX bytes, rootfs $ROOTFS_MAX bytes (partitions/max_image_size.sh)"

echo "=== root fs: $ROOTFS_NAME ($(date -r "$BASE_ROOTFS" '+%F %T'))"

echo "=== packing"
( cd "$STAGE" && ./sonix_firmware_packer.sh --base-rootfs "$BASE_ROOTFS" )

# The system's kernel and root fs as plain images, out of the package just
# written: chunks joined in order, checked against ota_update.in's md5.
extract_image() { # extract_image DIR IMG_NAME OUT
	local dir=$1 name=$2 out=$3 want have
	want=$(awk -F= -v n="$name" '/^img_name=/{i=$2} i==n && /^img_md5=/{print $2; exit}' "$dir/ota_update.in" | tr -d '\r ')
	cat "$dir/$name".[0-9][0-9][0-9][0-9].* >"$out.part"
	have=$(md5sum "$out.part" | cut -d' ' -f1)
	[ -n "$want" ] && [ "$want" = "$have" ] || { rm -f "$out.part"; die "$name in the package does not match its md5"; }
	mv "$out.part" "$out"
}

for model in "${packed[@]}"; do
	kdir=$OUTPUT/$model
	[ -s "$STAGE/$model.upt" ] || die "the packer wrote no $model.upt"
	upt=$model$SUFFIX.upt
	mv "$STAGE/$model.upt" "$kdir/$upt"
	echo "-> output/$model/$upt ($(stat -c %s "$kdir/$upt") bytes)"
	x=$STAGE/extract-$model
	rm -rf "$x"
	7z x -y -o"$x" "$kdir/$upt" >/dev/null || die "cannot open output/$model/$upt"
	d=$(ls -d "$x"/ota_v* | head -1)
	extract_image "$d" xImage "$kdir/kernel-system$SUFFIX.xImage"
	extract_image "$d" rootfs.squashfs "$kdir/rootfs-system$SUFFIX.squashfs"
	cmp -s "$kdir/kernel-system$SUFFIX.xImage" "$kdir/xImage" || die "[$model] the packed kernel is not output/$model/xImage"
	rm -rf "$x"
	echo "-> output/$model/kernel-system$SUFFIX.xImage, rootfs-system$SUFFIX.squashfs"
done
