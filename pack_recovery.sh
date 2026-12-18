#!/bin/bash
# Packs Zee's Recovery for a player: kernel2 (the kernel) and rootfs2 (the
# recovery's own Buildroot root fs). Nothing comes from HiBy's firmware.
#
#   ./build_kernel.sh r1                 the kernel: output/r1/xImage
#   ./build_rootfs.sh --recovery         the root fs and the app:
#                                        output/recovery-rootfs/
#   ./pack_recovery.sh r1                -> output/r1/kernel2-recovery.xImage
#                                           output/r1/rootfs2-recovery.squashfs
#
# (build_recovery.sh runs all of it.)
#
# rootfs2 is output/recovery-rootfs/rootfs.tar with:
#   /usr/bin/zees_recovery                  zees_recovery-<model>, the
#                                            player's own build of the app
#   /usr/share/zees-recovery/partition-table.bin (+ .md5)
#                                            the table of partitions/<model>.txt,
#                                            and partition-table-<variant>.bin
#                                            (+ .md5) for each
#                                            partitions/<model>-<variant>.txt:
#                                            the player's must be one of them
#                                            before "Install fastboot". The
#                                            bootloader itself is not in the
#                                            recovery: it comes from the
#                                            microSD card
#                                            (u-boot-hiby_<model>.zip)
# packed as squashfs, zstd, 128 KiB blocks. The kernel has every driver
# the recovery uses built in, so the root fs has no modules.
#
# Both have to fit their partitions, less two blocks kept for bad ones
# (partitions/max_image_size.sh): kernel2 is 0x500000 bytes (5 MiB),
# rootfs2 0x1800000 (24 MiB). Flash them together, with the fastboot of
# Zee's bootloader (./flash_recovery.sh):
#   fastboot flash kernel2 output/<model>/kernel2-recovery.xImage
#   fastboot flash rootfs2 output/<model>/rootfs2-recovery.squashfs
# Nothing in this script touches a device.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

die() { echo "error: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "usage: $0 r1|r3proii"
MODEL=$1
case $MODEL in r1|r3proii) ;; *) die "unknown model: $MODEL" ;; esac

BASE=$HERE/output/recovery-rootfs
TAR=$BASE/rootfs.tar
APP=$BASE/zees_recovery-$MODEL
XIMAGE=$HERE/output/$MODEL/xImage
STAGE=$HERE/build/recovery-$MODEL
OUT=$HERE/output/$MODEL/rootfs2-recovery.squashfs
KOUT=$HERE/output/$MODEL/kernel2-recovery.xImage
PARTS=$HERE/partitions/$MODEL.txt

for c in mksquashfs fakeroot python3; do
	command -v $c >/dev/null || die "$c is needed"
done
[ -f "$TAR" ] || die "no ${TAR#"$HERE"/}: run ./build_rootfs.sh --recovery"
[ -f "$APP" ] || die "no ${APP#"$HERE"/}: run ./build_rootfs.sh --recovery"
[ -f "$XIMAGE" ] || die "no ${XIMAGE#"$HERE"/}: run ./build_kernel.sh $MODEL"
[ -f "$PARTS" ] || die "no ${PARTS#"$HERE"/}"
# the largest images the partitions take
PART_SIZE=$("$HERE/partitions/max_image_size.sh" "$MODEL" rootfs2)
KERNEL_PART_SIZE=$("$HERE/partitions/max_image_size.sh" "$MODEL" kernel2)
[ "$(stat -c %s "$XIMAGE")" -le $KERNEL_PART_SIZE ] || die "${XIMAGE#"$HERE"/} is over the $KERNEL_PART_SIZE bytes kernel2 takes (partitions/max_image_size.sh)"

echo "=== staging ${STAGE#"$HERE"/}"
rm -rf "$STAGE"
mkdir -p "$STAGE"
# the player's table, then one for each partitions/<model>-<variant>.txt
# (another flash chip): the recovery takes the player's if it is one of them
python3 "$HERE/partitions/mkparttable.py" "$PARTS" "$STAGE/partition-table.bin"
for txt in "$HERE/partitions/$MODEL"-*.txt; do
	[ -f "$txt" ] || continue
	python3 "$HERE/partitions/mkparttable.py" "$txt" \
		"$STAGE/partition-table-$(basename "$txt" .txt | sed "s/^$MODEL-//").bin"
done
for t in "$STAGE"/partition-table*.bin; do
	md5sum "$t" | cut -d' ' -f1 >"$t.md5"
done

# One fakeroot session, so the owners, modes and device nodes of the tarball
# reach the image as Buildroot made them.
echo "=== packing"
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
fakeroot -- sh -e -c '
	R=$1/rootfs
	mkdir "$R"
	tar -xf "$2" -C "$R"
	install -m 0755 "$3" "$R/usr/bin/zees_recovery"
	mkdir -p "$R/usr/share/zees-recovery"
	install -m 0644 "$1"/partition-table*.bin "$1"/partition-table*.bin.md5 "$R/usr/share/zees-recovery/"
	mksquashfs "$R" "$4" -comp zstd -Xcompression-level 19 -b 131072 -noappend -no-progress >"$1/mksquashfs.log"
' sh "$STAGE" "$TAR" "$APP" "$OUT" || { cat "$STAGE/mksquashfs.log" >&2 2>/dev/null; die "packing failed"; }

SIZE=$(stat -c %s "$OUT")
if [ "$SIZE" -gt "$PART_SIZE" ]; then
	rm -f "$OUT"
	die "the image is $SIZE bytes, over the $PART_SIZE rootfs2 takes (partitions/max_image_size.sh)"
fi
cp "$XIMAGE" "$KOUT"
printf '  -> %s (%d bytes, %d%% of rootfs2)\n' "${OUT#"$HERE"/}" "$SIZE" $((SIZE * 100 / PART_SIZE))
printf '  -> %s (%d bytes, %d%% of kernel2)\n' "${KOUT#"$HERE"/}" "$(stat -c %s "$KOUT")" \
	$(($(stat -c %s "$KOUT") * 100 / KERNEL_PART_SIZE))
