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
# A build, whole or of one package (toolchain, <package>-rebuild,
# -reconfigure, -reinstall, -dirclean), shows a line per package and step; all
# of its output is in the log beside the result, build-rootfs.log, or
# build-rootfs-<target>.log for one package. Other arguments (menuconfig...)
# get the terminal as it is.
#
# The build is out of tree in build/buildroot-out; downloads are kept in
# build/br-dl. The first build compiles the toolchain and takes an hour or
# more; it wants about 8 GB of disk.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

BR_VERSION=2026.11
BR_SHA256=55ca95e9c864403ebd87e346110a68d8c079644e9922cd886872674e4797d616
BR_TARBALL=buildroot-$BR_VERSION.tar.xz
BR_URL=https://buildroot.org/downloads/$BR_TARBALL

DL=$BUILD/br-dl
SRC=$BUILD/buildroot-$BR_VERSION
OUT=$BUILD/buildroot-out
EXTERNAL=$HERE/buildroot
DEFCONFIG=sonix_hiby_defconfig
RESULT=$OUTPUT/rootfs
VARIANT=firmware

case "${1:-}" in
-h|--help) usage ;;
--recovery|--devtools)
	VARIANT=${1#--}
	shift
	# Its config uses the firmware build's toolchain.
	[ -x "$OUT/host/bin/mipsel-buildroot-linux-gnu-gcc" ] || "$0" toolchain
	DEFCONFIG=sonix_${VARIANT}_defconfig
	OUT=$BUILD/buildroot-$VARIANT-out
	RESULT=$OUTPUT/$VARIANT-rootfs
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

# br_logged [TARGET]: a build. Its output goes to the log, and Buildroot's own
# line for each package and step (">>> ...") to the terminal too; no terminal
# for the build, so that these come without escape codes and nothing waits for
# an answer that cannot be seen.
br_logged() {
	local log=$RESULT/build-rootfs${1:+-$1}.log
	task "Buildroot $BR_VERSION, $VARIANT${1:+: $1} (log: $log)"
	TERM=dumb br "$@" </dev/null 2>&1 | tee "$log" | sed -un 's/^>>> */  /p' ||
		{ log_end "$log"; exit 1; }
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
	case "$*" in
	*" "*) br "$@" ;;
	toolchain|*-rebuild|*-reconfigure|*-reinstall|*-dirclean) br_logged "$1" ;;
	*) br "$@" ;;
	esac
	exit 0
fi

br_logged
cp -f "$OUT/images/rootfs.tar" "$RESULT/rootfs.tar"
if [ $VARIANT = devtools ]; then
	result "$RESULT/rootfs.tar"
	exit 0
fi
if [ $VARIANT = recovery ]; then
	cp -f "$OUT"/images/zees_recovery-* "$RESULT/"
	for f in "$RESULT/rootfs.tar" "$OUT"/images/zees_recovery-*; do
		result "$RESULT/${f##*/}"
	done
	exit 0
fi
# the unstripped player, for addr2line and gdb (package/sonix-player)
[ ! -f "$OUT/images/sonix_player_debug" ] || cp -f "$OUT/images/sonix_player_debug" "$RESULT/"
result "$RESULT/rootfs.tar"
