#!/bin/bash
# Builds the base root filesystem of the firmware with Buildroot, from source:
# toolchain (gcc, glibc), BusyBox and the system's programs and libraries, for
# both players (they share one).
#
#   ./build_rootfs.sh                 build (or bring up to date)
#   ./build_rootfs.sh menuconfig      any other argument goes to Buildroot's
#                                     make: menuconfig, savedefconfig,
#                                     <package>-rebuild, clean...
#
# output/rootfs/rootfs.tar            the result, with Sonix Player in it
# output/rootfs/sonix_player_debug    the player, unstripped
#
#   ./build_rootfs.sh --recovery [...]   the recovery's root fs instead
#                                     (sonix_recovery_defconfig, built in
#                                     build/buildroot-recovery-out with the
#                                     toolchain of the build above, made
#                                     first if it is not there):
# output/recovery-rootfs/rootfs.tar   Zee's Recovery's root fs, without the app
# output/recovery-rootfs/zees_recovery-<model>[.debug]
#                                     the app, one per player
#
#   ./build_rootfs.sh --devtools [...]   the developer build's tools
#                                     (sonix_devtools_defconfig: i2c-tools,
#                                     nothing else, in
#                                     build/buildroot-devtools-out with the
#                                     same toolchain), for build_dev_firmware.sh:
# output/devtools-rootfs/rootfs.tar
#
# Buildroot itself is a release tarball (BR_VERSION below), checked against
# the SHA-256 published with it and unpacked into build/. The configuration
# and anything of ours is in buildroot/ (a BR2_EXTERNAL tree):
#
#   buildroot/configs/sonix_hiby_defconfig
#
# The build is out of tree in build/buildroot-out; downloads are kept in
# build/br-dl. The first build compiles the toolchain and takes an hour or
# more; it wants about 8 GB of disk.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BR_VERSION=2026.11
BR_SHA256=55ca95e9c864403ebd87e346110a68d8c079644e9922cd886872674e4797d616
BR_TARBALL=buildroot-$BR_VERSION.tar.xz
BR_URL=https://buildroot.org/downloads/$BR_TARBALL

BUILD=$HERE/build
DL=$BUILD/br-dl
SRC=$BUILD/buildroot-$BR_VERSION
OUT=$BUILD/buildroot-out
EXTERNAL=$HERE/buildroot
DEFCONFIG=sonix_hiby_defconfig
RESULT=$HERE/output/rootfs
VARIANT=firmware

die() { echo "error: $*" >&2; exit 1; }

case "${1:-}" in
-h|--help) sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
--recovery)
	shift
	# The recovery's config uses the firmware build's toolchain.
	[ -x "$OUT/host/bin/mipsel-buildroot-linux-gnu-gcc" ] || "$0" toolchain
	DEFCONFIG=sonix_recovery_defconfig
	OUT=$BUILD/buildroot-recovery-out
	RESULT=$HERE/output/recovery-rootfs
	VARIANT=recovery
	;;
--devtools)
	shift
	[ -x "$OUT/host/bin/mipsel-buildroot-linux-gnu-gcc" ] || "$0" toolchain
	DEFCONFIG=sonix_devtools_defconfig
	OUT=$BUILD/buildroot-devtools-out
	RESULT=$HERE/output/devtools-rootfs
	VARIANT=devtools
	;;
esac

mkdir -p "$DL" "$OUT" "$RESULT"

# Buildroot, checked before it is unpacked.
if [ ! -d "$SRC" ]; then
	if [ ! -f "$DL/$BR_TARBALL" ]; then
		wget -O "$DL/$BR_TARBALL.part" "$BR_URL"
		mv "$DL/$BR_TARBALL.part" "$DL/$BR_TARBALL"
	fi
	echo "$BR_SHA256  $DL/$BR_TARBALL" | sha256sum -c --quiet - || die "$BR_TARBALL: wrong SHA-256"
	tar -C "$BUILD" -xf "$DL/$BR_TARBALL"
fi

# Buildroot is a tarball unpacked inside this repository: git must not look
# above build/, or Buildroot takes this repository's commit for its own
# version ("-g<commit>-dirty" in /etc/os-release and the GCC version) and
# its date for SOURCE_DATE_EPOCH.
br() {
	GIT_CEILING_DIRECTORIES=$BUILD \
		make -C "$SRC" O="$OUT" BR2_EXTERNAL="$EXTERNAL" BR2_DL_DIR="$DL" "$@"
}

# An output folder belongs to the Buildroot version that made it: a new
# version needs a clean one. It is not removed here, because build_kernel.sh
# and build_uboot.sh use the GCC in build/buildroot-out.
if [ -f "$OUT/.config" ] && [ "$(cat "$OUT/.br-version" 2>/dev/null)" != "$BR_VERSION" ]; then
	old=$(cat "$OUT/.br-version" 2>/dev/null || echo 2025.02.x)
	die "$OUT was built by Buildroot $old, not $BR_VERSION: remove build/buildroot-out, build/buildroot-recovery-out, build/buildroot-devtools-out and build/br-cross, then build again"
fi

# The configuration comes from the defconfig whenever that is newer, so an
# edit there is never shadowed by an old .config.
if [ ! -f "$OUT/.config" ] || [ "$EXTERNAL/configs/$DEFCONFIG" -nt "$OUT/.config" ]; then
	br "$DEFCONFIG"
	echo "$BR_VERSION" >"$OUT/.br-version"
fi

if [ $# -gt 0 ]; then
	br "$@"
	exit 0
fi

br
cp -f "$OUT/images/rootfs.tar" "$RESULT/rootfs.tar"
if [ $VARIANT = devtools ]; then
	echo "-> output/devtools-rootfs/rootfs.tar ($(stat -c %s "$RESULT/rootfs.tar") bytes)"
	exit 0
fi
if [ $VARIANT = recovery ]; then
	cp -f "$OUT"/images/zees_recovery-* "$RESULT/"
	echo "-> output/recovery-rootfs/rootfs.tar ($(stat -c %s "$RESULT/rootfs.tar") bytes), zees_recovery-*"
	exit 0
fi
# the unstripped player, for addr2line and gdb (package/sonix-player)
[ ! -f "$OUT/images/sonix_player_debug" ] || cp -f "$OUT/images/sonix_player_debug" "$RESULT/"
echo "-> output/rootfs/rootfs.tar ($(stat -c %s "$RESULT/rootfs.tar") bytes)"
