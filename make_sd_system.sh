#!/bin/bash
# Puts a whole system on a microSD card, for the bootloader's "Boot from
# microSD": two partitions at the end of the card, after the music's. It
# needs root and the output of ./pack_firmware.sh in output/<model>/:
#
#   sudo ./make_sd_system.sh r1 /dev/sdX            add the partitions, or
#                                                   update the ones there
#   sudo ./make_sd_system.sh --format r1 /dev/sdX   ERASE the card first: one
#                                                   exFAT partition for music,
#                                                   then the system's two
#   ... --size MIB       the root fs partition's size when it is made
#                        (default: 128); the FAT one takes 32 more
#   ... --kernel FILE    another uImage than output/<model>/kernel-system.xImage
#   ... --rootfs FILE    another squashfs than rootfs-system.squashfs there
#   ... --reset-cmdline  write cmdline.txt anew when updating
#
# The partitions:
#
#   SONIX-SYS (FAT)   xImage        the kernel, the same as in flash
#                     cmdline.txt   its arguments. Edit it at will: lines that
#                                   start with # are comments, the rest is
#                                   joined with spaces. An update keeps it
#   the next one      the root fs: the squashfs image itself, no file system
#                     around it (a computer shows it as a read-only disk, or
#                     not at all)
#
# Without --format the card must have an MBR partition table with two free
# primary entries and unallocated space after the last partition. A card whose
# music partition fills it has none: shrink that partition first (gparted
# does FAT32; nothing shrinks exFAT), or use --format.
#
# To start it: hold Volume down at power-on, "Boot from microSD". The system
# in flash is not touched, but /usr/data (settings, pairings) is the same
# userdata partition for both. The card has to stay in while it runs.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LABEL=SONIX-SYS
BOOT_SIZE=32
SIZE=128
FORMAT=0
RESET_CMDLINE=0
KERNEL=
ROOTFS=
ARGS=()

die() { echo "error: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
	case "$1" in
	--format) FORMAT=1 ;;
	--reset-cmdline) RESET_CMDLINE=1 ;;
	--size|--kernel|--rootfs)
		[ $# -ge 2 ] || die "$1 needs a value"
		case "$1" in
		--size) SIZE=$2 ;;
		--kernel) KERNEL=$2 ;;
		--rootfs) ROOTFS=$2 ;;
		esac
		shift ;;
	-h|--help) sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	-*) die "unknown argument: $1 (see --help)" ;;
	*) ARGS+=("$1") ;;
	esac
	shift
done
[ ${#ARGS[@]} -eq 2 ] || die "usage: $0 [options] r1|r3proii /dev/sdX (see --help)"
MODEL=${ARGS[0]}
DISK=${ARGS[1]}
case "$MODEL" in r1|r3proii) ;; *) die "unknown model: $MODEL (r1 or r3proii)" ;; esac
[[ $SIZE =~ ^[0-9]+$ ]] && [ "$SIZE" -ge 64 ] && [ "$SIZE" -le 4096 ] || die "--size: 64 to 4096 (MiB)"
KERNEL=${KERNEL:-$HERE/output/$MODEL/kernel-system.xImage}
ROOTFS=${ROOTFS:-$HERE/output/$MODEL/rootfs-system.squashfs}

# --- checks -------------------------------------------------------------------
for f in "$KERNEL" "$ROOTFS"; do
	[ -f "$f" ] || die "no $f: run ./pack_firmware.sh $MODEL"
done
[ "$(head -c 4 "$KERNEL" | od -An -tx1 | tr -d ' \n')" = 27051956 ] || die "$KERNEL is not a uImage"
[ "$(head -c 4 "$ROOTFS")" = hsqs ] || die "$ROOTFS is not a squashfs image"
kernel_size=$(stat -Lc %s "$KERNEL")
rootfs_size=$(stat -Lc %s "$ROOTFS")
for tool in sfdisk mkfs.fat lsblk blkid python3; do
	command -v $tool >/dev/null || die "$tool is needed"
done
[ "$(id -u)" = 0 ] || die "run it as root (sudo)"
[ -b "$DISK" ] || die "$DISK is not a block device"
DISK=$(readlink -f "$DISK")
name=${DISK##*/}
[ -e "/sys/block/$name" ] || die "$DISK is a partition: give the whole card"
[ -z "$(ls "/sys/block/$name/holders" 2>/dev/null)" ] || die "$DISK is in use"
# never a computer's own disk
case "$name" in
mmcblk*) ;;
*) [ "$(cat "/sys/block/$name/removable")" = 1 ] || [ "${ALLOW_FIXED_DISK:-0}" = 1 ] ||
	die "$DISK is not a removable disk (ALLOW_FIXED_DISK=1 if it is the card all the same)" ;;
esac
if grep -qE "^$DISK(p?[0-9]+)? " /proc/mounts; then
	grep -E "^$DISK(p?[0-9]+)? " /proc/mounts >&2
	die "$DISK is mounted: unmount it first"
fi

# --- the partitions -----------------------------------------------------------
# table: label type, disk id, then NODE START SIZE TYPE a line, in 512-byte
# sectors and in the order they lie on the card
table() {
	{ sfdisk -J "$DISK" 2>/dev/null || true; } | python3 -c '
import json, sys
try:
    t = json.load(sys.stdin)["partitiontable"]
except ValueError:
    sys.exit(0)
if t.get("sectorsize", 512) != 512:
    sys.exit("sectors of %d bytes" % t["sectorsize"])
print(t["label"], t["id"])
for p in sorted(t.get("partitions", []), key=lambda p: p["start"]):
    print(p["node"], p["start"], p["size"], p["type"])'
}
# wait_node NODE: udev makes it a moment after the table is written
wait_node() {
	for _ in $(seq 50); do [ -b "$1" ] && return 0; sleep 0.1; done
	die "no $1 after partitioning: take the card out, put it back and run this again"
}
# the partition N from the end, 1 the last: its line of table
from_end() { table | tail -n +2 | tail -n "$1" | head -1; }
label_of() { blkid -p -s LABEL -o value "$1" 2>/dev/null || true; }

sectors=$(cat "/sys/block/$name/size")
boot_want=$((BOOT_SIZE * 2048))
root_want=$((SIZE * 2048))
want=$((boot_want + root_want))
echo "card: $DISK, $((sectors / 2048)) MiB, $(cat "/sys/block/$name/device/model" 2>/dev/null || echo "no model name")"

if [ "$FORMAT" = 1 ]; then
	command -v mkfs.exfat >/dev/null || die "mkfs.exfat is needed (exfatprogs)"
	music=$((sectors - 2048 - want))
	# 1 MiB steps, and the end of the card where the system's one ends
	music=$((music / 2048 * 2048))
	[ "$music" -ge "$want" ] || die "the card is too small"
	lsblk -o NAME,SIZE,FSTYPE,LABEL "$DISK" || true
	read -r -p "ERASE everything on $DISK? Type yes: " answer
	[ "$answer" = yes ] || die "nothing was changed"
	sfdisk -q --wipe always --wipe-partitions always "$DISK" <<-TABLE
		label: dos
		start=2048, size=$music, type=7
		start=$((2048 + music)), size=$boot_want, type=e
		start=$((2048 + music + boot_want)), size=$root_want, type=83
	TABLE
	first=$(table | sed -n 2p | cut -d' ' -f1)
	wait_node "$first"
	mkfs.exfat -L MUSIC "$first" >/dev/null
	new=1
else
	t=$(table)
	[ -n "$t" ] || die "no partition table on $DISK (a card formatted whole): --format makes one, erasing the card"
	[ "$(head -1 <<<"$t" | cut -d' ' -f1)" = dos ] || die "the partition table of $DISK is not an MBR one: the bootloader reads only those"
	count=$(tail -n +2 <<<"$t" | grep -c . || true)
	new=1
	if [ "$count" -gt 0 ]; then
		last=$(from_end 1)
		[ "$(label_of "${last%% *}")" != "$LABEL" ] ||
			die "${last%% *} ($LABEL) has no root fs partition after it: delete it and run this again"
	fi
	if [ "$count" -gt 1 ]; then
		prev=$(from_end 2)
		if [ "$(label_of "${prev%% *}")" = "$LABEL" ]; then
			[ "${last##* }" = 83 ] || die "${last%% *}, after $LABEL, is not a root fs partition (type 83)"
			new=0
		fi
	fi
	if [ $new = 1 ]; then
		[ "$count" -le 2 ] || die "$DISK has $count partitions: two free primary entries are needed"
		end=2048
		[ "$count" = 0 ] || end=$(awk '{ print $2 + $3 }' <<<"$last")
		start=$(((sectors - want) / 2048 * 2048))
		[ "$start" -ge "$end" ] ||
			die "only $(((sectors - end) / 2048)) MiB free after the last partition, $((BOOT_SIZE + SIZE)) needed (see --help)"
		sfdisk -q --append --wipe-partitions always "$DISK" <<-TABLE
			start=$start, size=$boot_want, type=e
			start=$((start + boot_want)), size=$root_want, type=83
		TABLE
	fi
fi
node=$(from_end 2 | cut -d' ' -f1)
read -r root_node _ root_sectors _ <<<"$(from_end 1)"
wait_node "$node"
wait_node "$root_node"
[ "$rootfs_size" -le $((root_sectors * 512)) ] ||
	die "$root_node is too small: $((rootfs_size / 1048576 + 1)) MiB needed"
[ $new = 0 ] || mkfs.fat -F 16 -n "$LABEL" "$node" >/dev/null

# --- the files ----------------------------------------------------------------
mnt=$(mktemp -d)
trap 'umount "$mnt" 2>/dev/null || true; rmdir "$mnt"' EXIT
mount -t vfat "$node" "$mnt"

# the old kernel is replaced, not kept beside the new one
have=$(df --output=avail -B1 "$mnt" | tail -1)
[ ! -f "$mnt/xImage" ] || have=$((have + $(stat -c %s "$mnt/xImage")))
[ "$have" -ge $((kernel_size + 65536)) ] || die "$node is too small: $((kernel_size / 1048576 + 1)) MiB needed"

rm -f "$mnt/xImage"
cp "$KERNEL" "$mnt/xImage"
dd if="$ROOTFS" of="$root_node" bs=1M conv=fsync status=none

if [ ! -f "$mnt/cmdline.txt" ] || [ $RESET_CMDLINE = 1 ]; then
	# the partition by the table's ID and its number, whatever the card is
	# called: mmcblk1 with these kernels
	id=$(table | head -1 | cut -d' ' -f2)
	num=$(grep -oE '[0-9]+$' <<<"$root_node")
	cat >"$mnt/cmdline.txt" <<-CMDLINE
		# The kernel's arguments. Lines starting with # are left out, the others
		# are joined with spaces. "mem=" is added by the bootloader.
		console=ttyS2,3000000n8 quiet
		init=/linuxrc flashtype=nand
		# the partition after this one: the root file system
		root=PARTUUID=${id#0x}-$(printf %02x "$num") rootfstype=squashfs rootwait ro
		# after a kernel panic, restart after 10 s (into the system in flash)
		panic=10
	CMDLINE
fi
sync
umount "$mnt"
# read back from the card, not from memory
blockdev --flushbufs "$node" "$root_node"
mount -t vfat -o ro "$node" "$mnt"
cmp "$KERNEL" "$mnt/xImage" || die "the kernel on the card differs"
cmp -n "$rootfs_size" "$ROOTFS" "$root_node" || die "the root fs on the card differs"
umount "$mnt"
echo "$node, $root_node: $([ $new = 1 ] && echo made || echo updated), $MODEL system on them"
echo "hold Volume down at power-on, then \"Boot from microSD\""
