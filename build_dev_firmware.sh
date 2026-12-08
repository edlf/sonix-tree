#!/bin/bash
# Builds the developer firmware: the normal firmware (build_firmware.sh),
# plus raw I2C access from user space, which the normal one leaves out:
#
#   i2c-dev.ko                 the kernel's i2c-dev (CONFIG_I2C_CHARDEV=m),
#                              in /module_driver and loaded at boot: the
#                              buses as /dev/i2c-N
#   i2cdetect, i2cdump, i2cget, i2cset, i2ctransfer
#                              i2c-tools, with its libi2c, in /usr/sbin and
#                              /usr/lib
#
#   ./build_dev_firmware.sh             both players, everything below
#   ./build_dev_firmware.sh [OPTIONS]   build_firmware.sh's options, passed
#                                       on: --with-uboot, --battery-4v2,
#                                       --skip-kernel, --jobs N
#
# 1. build_firmware.sh [OPTIONS]
#                              the kernel, the root fs and the normal
#                              output/<model>/<model>.upt
# 2. build_rootfs.sh --devtools
#                              i2c-tools alone (sonix_devtools_defconfig),
#                              with the firmware's toolchain, into
#                              output/devtools-rootfs/rootfs.tar
# 3. output/rootfs-dev/rootfs.tar
#                              output/rootfs/rootfs.tar with the tools added
# 4. pack_firmware.sh --dev    output/<model>/<model>-dev.upt, and
#                              kernel-system-dev.xImage and
#                              rootfs-system-dev.squashfs beside it
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BASE=$HERE/output/rootfs/rootfs.tar
TOOLS=$HERE/output/devtools-rootfs/rootfs.tar
DEV_DIR=$HERE/output/rootfs-dev
DEV=$DEV_DIR/rootfs.tar
# what is taken out of the devtools root fs
TOOL_FILES=(./usr/sbin/i2cdetect ./usr/sbin/i2cdump ./usr/sbin/i2cget ./usr/sbin/i2cset
	./usr/sbin/i2ctransfer)
TOOL_LIBS='./usr/lib/libi2c.so*'

die() { echo "error: $*" >&2; exit 1; }
step() { echo; echo "##### $*"; }

case "${1:-}" in
-h|--help) sed -n '2,/^set -euo pipefail/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
esac

step "1/4 the normal firmware"
"$HERE/build_firmware.sh" "$@"

step "2/4 the developer tools"
"$HERE/build_rootfs.sh" --devtools

step "3/4 the developer root fs"
work=$(mktemp -d "$HERE/build/devtools.XXXXXX")
trap 'rm -rf "$work"' EXIT
tar -xf "$TOOLS" -C "$work" --wildcards "${TOOL_FILES[@]}" "$TOOL_LIBS" ||
	die "output/devtools-rootfs/rootfs.tar lacks the i2c-tools files"
mkdir -p "$DEV_DIR"
cp -f "$BASE" "$DEV.part"
for f in "${TOOL_FILES[@]}"; do
	tar -tf "$BASE" "$f" >/dev/null 2>&1 && die "output/rootfs/rootfs.tar already has $f"
done
(cd "$work" && tar -rf "$DEV.part" --owner=0 --group=0 --numeric-owner \
	"${TOOL_FILES[@]}" $TOOL_LIBS)
mv "$DEV.part" "$DEV"
echo "-> output/rootfs-dev/rootfs.tar, added: $(cd "$work" && ls "${TOOL_FILES[@]}" $TOOL_LIBS | sed 's|^\./||' | tr '\n' ' ')"

step "4/4 packing the developer firmware"
"$HERE/pack_firmware.sh" --dev

echo
for upt in "$HERE"/output/*/*-dev.upt; do
	echo "done: ${upt#"$HERE"/}"
done
