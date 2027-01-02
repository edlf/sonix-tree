#!/bin/bash
# The largest image the build lets into a partition, in bytes:
#
#   partitions/max_image_size.sh MODEL PARTITION
#
# The partition's size in partitions/MODEL.txt, less RESERVE_BLOCKS erase
# blocks: room for blocks that go bad. The raw partitions are written with
# bad blocks skipped, so an image that fills its partition exactly cannot be
# written once one of its blocks has gone bad. Both NAND chips of the players
# (Zbit ZB35Q01C, Winbond W25N04KV) erase 128 KiB at a time.
#
# uboot keeps its whole size: the boot ROM and the SPL read it at fixed
# offsets, so it has no bad blocks to skip.
#
# build_kernel.sh (kernel), pack_firmware.sh (kernel and rootfs, for the
# player's packer) and pack_recovery.sh (kernel2 and rootfs2) check against it.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../common.sh"

ERASE_BLOCK=$((0x20000))
RESERVE_BLOCKS=2

case "${1:-}" in
-h|--help) usage ;;
esac
[ $# -eq 2 ] || die "usage: $0 MODEL PARTITION (see --help)"
txt=$HERE/partitions/$1.txt
[ -f "$txt" ] || die "no partitions/$1.txt"
hex=$(awk -v p="$2" '$1 == p { print $3; exit }' "$txt")
[ -n "$hex" ] || die "no partition $2 in partitions/$1.txt"
size=$((hex))
[ $((size % ERASE_BLOCK)) -eq 0 ] || die "$2 in partitions/$1.txt is not a whole number of erase blocks"
if [ "$2" = uboot ]; then
	echo "$size"
else
	echo $((size - RESERVE_BLOCKS * ERASE_BLOCK))
fi
