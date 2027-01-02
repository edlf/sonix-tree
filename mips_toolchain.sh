# Sourced by build_kernel.sh and build_uboot.sh, after common.sh: picks the
# MIPS GCC that builds the kernel and U-Boot, and sets CROSS (the
# CROSS_COMPILE prefix, a full path) and GCC.
#
#   mips_toolchain VAR_NAME
#
# In this order:
#   1. $VAR_NAME, a bin/ folder with mips-linux-gnu-gcc (or with
#      mipsel-linux-gnu-gcc)
#   2. mips-linux-gnu-gcc on the PATH (Ubuntu's gcc-mips-linux-gnu, until
#      Ubuntu 26.04 dropped it)
#   3. the GCC Buildroot builds for the root fs (build_rootfs.sh), made
#      first if it is not there. It is called past Buildroot's wrapper,
#      which adds -fPIE -pie, -fstack-protector-strong and the target
#      sysroot: right for the root fs's programs, wrong for a kernel or a
#      boot loader. build/br-cross/ has a mipsel-buildroot-linux-gnu-gcc
#      that runs the real GCC with the arguments it is given, and nothing
#      else; the binutils are Buildroot's own (they are not wrapped).
#
# The Ingenic SDK's GCC 7.2 is refused: the build folders are shared.

mips_toolchain() {
	local var=$1 dir=${!1:-} p
	local here=${HERE:?}
	local br=$here/build/buildroot-out/host/bin
	local brp=mipsel-buildroot-linux-gnu-
	local cross=$here/build/br-cross

	CROSS=
	if [ -n "$dir" ]; then
		for p in mips-linux-gnu- mipsel-linux-gnu-; do
			[ -x "$dir/${p}gcc" ] && { CROSS=$dir/$p; break; }
		done
		[ -n "$CROSS" ] || die "no mips-linux-gnu-gcc or mipsel-linux-gnu-gcc in $var=$dir"
	elif p=$(command -v mips-linux-gnu-gcc); then
		CROSS=${p%gcc}
	else
		if [ ! -x "$br/${brp}gcc.br_real" ]; then
			info "no mips-linux-gnu-gcc on the PATH: building Buildroot's toolchain (./build_rootfs.sh toolchain)"
			"$here/build_rootfs.sh" toolchain || die "./build_rootfs.sh toolchain failed"
		fi
		[ -x "$br/${brp}gcc.br_real" ] || die "no $br/${brp}gcc.br_real after ./build_rootfs.sh toolchain"
		mkdir -p "$cross"
		local f t
		for f in "$br/$brp"*; do
			t=$(basename "$f")
			case "$t" in
			*.br_real) continue ;;
			"${brp}gcc"|"${brp}cc"|"${brp}cpp"|"${brp}c++"|"${brp}g++")
				printf '#!/bin/sh\nexec "%s" "$@"\n' "$f.br_real" >"$cross/$t.tmp"
				chmod 755 "$cross/$t.tmp"
				mv "$cross/$t.tmp" "$cross/$t" ;;
			*) ln -sfn "$f" "$cross/$t" ;;
			esac
		done
		CROSS=$cross/$brp
	fi
	GCC=${CROSS}gcc
	case "$("$GCC" --version | head -1)" in
	*Ingenic*) die "the GCC found ($GCC) is the Ingenic SDK's: take it off the PATH" ;;
	esac
}
