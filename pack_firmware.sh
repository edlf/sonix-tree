#!/bin/bash
# Packs the Sonix Player firmware (.upt) with the 6.6 kernel, from what
# build_kernel.sh left in output/<model>/kernel-6.6/:
#
#   ./build_kernel.sh                   (first)
#   ./build_rootfs.sh                   (first)
#   ./pack_firmware.sh                  both players: r1 and r3proii
#   ./pack_firmware.sh r1               only the ones named
#   ./pack_firmware.sh --strip-debug-tools
#                                       passed on to the packer
#   ./pack_firmware.sh --stock-rootfs
#                                       on the stock root fs, not the one
#                                       build_rootfs.sh built
#
# The root fs is output/rootfs/rootfs.tar, from ./build_rootfs.sh (Buildroot):
# the packer takes the stock firmware's own files onto it (its step 1b).
# Without that file, or with --stock-rootfs, the stock root fs is used.
#
# sonix_player, sonix_launch and sonix_logo come with the root fs: Buildroot
# builds them (buildroot/package/sonix-player) and they are taken out of
# rootfs.tar for the packer. On the stock root fs they are the ones
# `make target` left in sonix-player/sonix-player (the Rockbox toolchain).
#
# output/<model>/kernel-6.6/
#   <model>.upt                the firmware
#   kernel-system.xImage,      the system's kernel and root fs as plain
#   rootfs-system.squashfs     images, taken back out of that .upt (what
#                              flash_system.sh flashes)
#
# The packer is sonix-player/sonix-packer/sonix_firmware_packer.sh, run
# unchanged from a copy of its folder in build/pack66/. What it is given:
#
#   kernel/xImage-<DIR>        output/<model>/kernel-6.6/xImage
#   assets/<DIR>/module_driver/
#                              output/<model>/kernel-6.6/module_driver/ in
#                              place of the asset folder: the 6.6 scripts
#                              and modules, none of the stock (4.4) ones
#   <model>_original.upt       the stock firmware with its /module_driver
#                              cleaned first (below), so that none of its 4.4
#                              modules is left there to load on 6.6
#   kernel/modules.builtin-<DIR>
#                              written here: the .ko files still in that
#                              cleaned /module_driver that the 6.6 folder does
#                              not have, for the packer to remove
#
# The cleaning: every file of the stock /module_driver goes, the scripts as
# well as the modules, unless
#   - the 6.6 folder has a file of that name (the overlay replaces it);
#   - something else in the stock root fs names it: a stock script that stays
#     runs it (the R1's aic8800_fdrv.load, run by aic_radio.sh when Wi-Fi
#     goes on); these are listed as they are kept;
#   - it is the R3 Pro II's sa_sound_hbc3000.ko: the packer takes the HBC3000
#     configuration (lib/firmware/hbc3000.fw, which the 6.6 driver loads) out
#     of the stock module, and only while it is there. The list above then
#     removes it from the image.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PACKER_SRC=$HERE/sonix-player/sonix-packer
PLAYER_DIR=$HERE/sonix-player/sonix-player
STAGE=$HERE/build/pack66
OUTPUT=$HERE/output
# model in output/ and original_firmware/ | folder name in the packer
ALL_MODELS=("r1|R1" "r3proii|R3PII")

die() { echo "error: $*" >&2; exit 1; }

PACKER_ARGS=()
WANT=()
STOCK_ROOTFS=0
while [ $# -gt 0 ]; do
	case "$1" in
	--strip-debug-tools) PACKER_ARGS+=("$1") ;;
	--stock-rootfs) STOCK_ROOTFS=1 ;;
	-h|--help) sed -n '2,/^set -euo pipefail/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	r1|r3proii) WANT+=("$1") ;;
	*) die "unknown argument: $1 (see --help)" ;;
	esac
	shift
done
MODELS=()
for entry in "${ALL_MODELS[@]}"; do
	if [ ${#WANT[@]} -eq 0 ] || [[ " ${WANT[*]} " == *" ${entry%%|*} "* ]]; then
		MODELS+=("$entry")
	fi
done

[ -f "$PACKER_SRC/sonix_firmware_packer.sh" ] || die "no packer in $PACKER_SRC"
PLAYER_BINS=(sonix_player sonix_launch sonix_logo)
BASE_ROOTFS=$HERE/output/rootfs/rootfs.tar
if [ "$STOCK_ROOTFS" = 0 ] && [ -f "$BASE_ROOTFS" ]; then
	for f in "${PLAYER_BINS[@]}"; do
		tar -tf "$BASE_ROOTFS" "./usr/bin/$f" >/dev/null 2>&1 ||
			die "output/rootfs/rootfs.tar has no usr/bin/$f: rebuild it with ./build_rootfs.sh (BR2_PACKAGE_SONIX_PLAYER)"
	done
else
	STOCK_ROOTFS=1
	for f in "${PLAYER_BINS[@]}"; do
		[ -f "$PLAYER_DIR/$f" ] || die "no $PLAYER_DIR/$f: run 'make target' in sonix-player/sonix-player"
	done
fi
for tool in rsync 7z unsquashfs mksquashfs; do
	command -v $tool >/dev/null || die "$tool is needed"
done

ISO_TOOL=
for tool in mkisofs genisoimage xorrisofs; do # as the packer picks it
	if command -v $tool >/dev/null; then ISO_TOOL=$tool; break; fi
done
[ -n "$ISO_TOOL" ] || die "mkisofs, genisoimage or xorrisofs is needed"

echo "=== staging the packer in build/pack66"
mkdir -p "$STAGE"
# the packer's own folder, minus anything a previous run left behind
rsync -a --delete --exclude=temp/ --exclude=squashfs-root/ --exclude='*.upt' \
	--exclude=rootfs_original.squashfs --exclude='extract-*/' --exclude='clean-stock/' "$PACKER_SRC/" "$STAGE/"
if [ "$STOCK_ROOTFS" = 0 ]; then
	tar -xf "$BASE_ROOTFS" -C "$STAGE" --strip-components=3 "${PLAYER_BINS[@]/#/./usr/bin/}"
	echo "player: from output/rootfs/rootfs.tar"
else
	cp "${PLAYER_BINS[@]/#/$PLAYER_DIR/}" "$STAGE/"
	echo "player: from sonix-player/sonix-player"
fi
find "$STAGE" -maxdepth 1 -name '*.upt' -delete
# Only the models packed here get a kernel: the packer would otherwise put the
# checkout's own kernel/xImage-<DIR> into a model not asked for.
rm -f "$STAGE"/kernel/xImage-* "$STAGE"/kernel/modules.builtin-*

# clean_stock UPT OUT_UPT MD66: OUT_UPT is the stock UPT with its
# /module_driver cleaned (see above) against MD66, the 6.6 module_driver/.
# Prints the module names of the .ko files left in it.
clean_stock() {
	local upt=$1 out=$2 md66=$3 x=$STAGE/clean-stock f name root
	rm -rf "$x" && mkdir -p "$x/iso"
	7z x -y -o"$x/iso" "$upt" >/dev/null || die "cannot open $upt"
	[ -d "$x/iso/ota_v0" ] || die "$upt has no ota_v0 folder"
	cat "$x"/iso/ota_v0/rootfs.squashfs.* >"$x/rootfs.squashfs"
	root=$x/root
	unsquashfs -f -d "$root" "$x/rootfs.squashfs" >/dev/null
	for f in "$root"/module_driver/*; do
		[ -f "$f" ] || continue
		name=$(basename "$f")
		[ ! -e "$md66/$name" ] || continue
		[ "$name" != sa_sound_hbc3000.ko ] || continue
		if grep -rqwF --exclude-dir=module_driver -- "$name" "$root"; then
			echo "    module_driver/$name kept: named by $(grep -rlwF --exclude-dir=module_driver -- "$name" "$root" | sed "s|^$root/||" | tr '\n' ' ')" >&2
			continue
		fi
		rm -f "$f"
		echo "    module_driver/$name removed" >&2
	done
	# Back as the packer reads it: one rootfs chunk (it joins them all and
	# writes its own), the rest of the package as it was.
	rm -f "$x"/iso/ota_v0/rootfs.squashfs.* "$x/rootfs.squashfs"
	mksquashfs "$root" "$x/iso/ota_v0/rootfs.squashfs.0000.cleaned" -comp lzo -all-root -noappend >/dev/null
	rm -f "$out"
	"$ISO_TOOL" -o "$out" -J -r "$x/iso" >/dev/null 2>&1 || die "$ISO_TOOL could not write $out"
	(cd "$root/module_driver" && ls -- *.ko 2>/dev/null | sed 's/\.ko$//' | tr - _ | sort -u || true)
	rm -rf "$x"
}

packed=()
for entry in "${MODELS[@]}"; do
	IFS='|' read -r model dir <<<"$entry"
	k66=$OUTPUT/$model/kernel-6.6
	shopt -s nullglob
	stock=("$HERE/original_firmware/$model("*").upt" "$HERE/original_firmware/$model.upt")
	shopt -u nullglob
	if [ ${#stock[@]} -eq 0 ]; then
		echo "[$model] no original_firmware/$model(...).upt: skipped"
		[ ${#WANT[@]} -eq 0 ] || die "[$model] cannot be packed without its stock firmware"
		continue
	fi
	[ -f "$k66/xImage" ] && [ -f "$k66/module_driver/driver_default_init_script.sh" ] ||
		die "[$model] no 6.6 kernel in output/$model/kernel-6.6: run ./build_kernel.sh $model"
	echo "[$model] stock firmware: $(basename "${stock[0]}"), cleaning its /module_driver"
	cp "$k66/xImage" "$STAGE/kernel/xImage-$dir"
	left=$(clean_stock "${stock[0]}" "$STAGE/${model}_original.upt" "$k66/module_driver")

	md=$STAGE/assets/$dir/module_driver
	keep_hbc=
	[ ! -f "$md/sa_sound_hbc3000.ko" ] || keep_hbc=$(mktemp "$STAGE/hbc.XXXXXX")
	[ -z "$keep_hbc" ] || cp "$md/sa_sound_hbc3000.ko" "$keep_hbc"
	rm -rf "$md" && mkdir -p "$md"
	cp -a "$k66/module_driver/." "$md/"
	if [ -n "$keep_hbc" ]; then
		[ ! -e "$md/sa_sound_hbc3000.ko" ] || die "[$model] the 6.6 module_driver has a sa_sound_hbc3000.ko"
		mv "$keep_hbc" "$md/sa_sound_hbc3000.ko"
	fi

	# stock modules still there that the 6.6 folder does not load: removed
	# by the packer
	ours=$(cd "$k66/module_driver" && ls -- *.ko 2>/dev/null | sed 's/\.ko$//' | tr - _ | sort -u || true)
	comm -23 <(echo "$left" | sed '/^$/d') <(echo "$ours" | sed '/^$/d') \
		>"$STAGE/kernel/modules.builtin-$dir"
	echo "[$model] kernel output/$model/kernel-6.6/xImage, module_driver/: $(ls "$k66/module_driver" | tr '\n' ' ')"
	echo "[$model] stock modules left for the packer to remove: $(tr '\n' ' ' <"$STAGE/kernel/modules.builtin-$dir")"
	packed+=("$model")
done
[ ${#packed[@]} -gt 0 ] || die "nothing to pack: no stock firmware in original_firmware/"

if [ "$STOCK_ROOTFS" = 0 ]; then
	echo "=== root fs: output/rootfs/rootfs.tar ($(date -r "$BASE_ROOTFS" '+%F %T'))"
	PACKER_ARGS+=(--base-rootfs "$BASE_ROOTFS")
else
	echo "=== root fs: the stock firmware's"
fi

echo "=== packing"
( cd "$STAGE" && ./sonix_firmware_packer.sh ${PACKER_ARGS[@]+"${PACKER_ARGS[@]}"} )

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
	k66=$OUTPUT/$model/kernel-6.6
	[ -s "$STAGE/$model.upt" ] || die "the packer wrote no $model.upt"
	mv "$STAGE/$model.upt" "$k66/$model.upt"
	echo "-> output/$model/kernel-6.6/$model.upt ($(stat -c %s "$k66/$model.upt") bytes)"
	x=$STAGE/extract-$model
	rm -rf "$x"
	7z x -y -o"$x" "$k66/$model.upt" >/dev/null || die "cannot open output/$model/kernel-6.6/$model.upt"
	d=$(ls -d "$x"/ota_v* | head -1)
	extract_image "$d" xImage "$k66/kernel-system.xImage"
	extract_image "$d" rootfs.squashfs "$k66/rootfs-system.squashfs"
	cmp -s "$k66/kernel-system.xImage" "$k66/xImage" || die "[$model] the packed kernel is not output/$model/kernel-6.6/xImage"
	rm -rf "$x"
	echo "-> output/$model/kernel-6.6/kernel-system.xImage, rootfs-system.squashfs"
done
