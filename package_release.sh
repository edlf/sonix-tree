#!/bin/bash
# Puts what is flashed to a player into zips, with the scripts that flash it,
# for Linux/macOS (flash.sh) and Windows (flash.bat): per player one with
# everything, and one each for the system, the recovery and the bootloader:
#
#   ./package_release.sh                 r1 and r3proii
#   ./package_release.sh r3proii         only the ones named
#   ./package_release.sh --legal-info ...  also the licences zip (below)
#   ./package_release.sh --sources ...   also the sources, and HiBy's files
#                                        (and the licences zip)
#
# output/release/, the files at the top of each zip (no folder):
#   sonix-<model>-<version>.zip           everything below
#   sonix-<model>-system-<version>.zip    the system
#   sonix-<model>-recovery-<version>.zip  Zee's Recovery
#   sonix-<model>-uboot-<version>.zip     Zee's bootloader, both images
#
#   kernel-system.xImage       the system: the 6.18 kernel  -> kernel
#   rootfs-system.squashfs     the system root fs           -> rootfs
#   kernel2-recovery.xImage    Zee's Recovery: the kernel   -> kernel2
#   rootfs2-recovery.squashfs  Zee's Recovery: its root fs  -> rootfs2
#   u-boot-hiby_<model>.bin    Zee's bootloader (SPL + U-Boot, with the
#                              partition table of partitions/<model>.txt,
#                              which fastboot writes with it; refused if
#                              the player's partitions are laid out
#                              otherwise: only "rootfs"/"rootfs2" may differ,
#                              unless "fastboot oem allow-table-update" came
#                              first)
#                                                           -> uboot
#   u-boot-hiby_<model>-cloner.bin
#                              the same, partition table blank: for
#                              Ingenic's USB boot tool (cloner), or to keep
#                              the player's table; the scripts don't flash it
#   flash.sh, flash.bat        flash what the zip holds. The full one: the
#                              system and recovery, or "system" /
#                              "recovery" / "uboot" only
#   README.txt                 how
#
# The images come from ./pack_firmware.sh (output/<model>/),
# ./build_recovery.sh and ./build_uboot.sh (output/<model>/); build them
# first. A missing image is reported with the script to run, and the zips
# that need it (and the full one) are skipped: the others are still made,
# and the script ends with the list of skipped zips and exit status 1.
# <version> is sonix-tree's `git describe`.
#
# --legal-info also makes output/release/sonix-legal-info-<version>.zip: what
# Buildroot's legal-info says of the two root fs (./build_rootfs.sh legal-info
# and ./build_rootfs.sh --recovery legal-info, run here): the packages, their
# versions and licences and the licence texts, without the sources. With the
# Linux and U-Boot licences, which Buildroot does not build.
#
# --sources adds two:
#   sonix-sources-<version>/         a folder: every source the images are
#                                    built from, as the archives they come in
#                                    (hard links into build/ where it can):
#     sonix-tree/*.tar.gz            sonix-tree and each submodule (kernel,
#                                    uboot, sonix-player, recovery), from git:
#                                    the commit, with uncommitted changes to
#                                    tracked files; untracked files are not in
#                                    it. Unpacked together they make the tree.
#     buildroot/                     the Buildroot release, and legal-info's
#                                    full output for both root fs: the third
#                                    party sources and the host tools' ones.
#                                    The local packages' (sonix-player,
#                                    zees-recovery, bt_uart_setup) are left out
#                                    there: Buildroot copies their folders as
#                                    they are, build output and keys included,
#                                    and they are in sonix-tree/ already.
#   sonix-hiby-files-<version>.zip   the stock firmware's files the images
#                                    carry and that have no source (the
#                                    packer's STOCK_FILES and the HBC3000
#                                    configuration), per player, taken out of
#                                    the system root fs that is packaged
#
# The flash scripts need fastboot (Android platform-tools) and the player in
# the fastboot of Zee's bootloader. They check that the player is the one the
# images are for (fastboot's "product": hiby_r1 / hiby_r3proii) before
# writing anything, and wait a second after each flash, until the player's
# busy flag is cleared. The bootloader is only written when asked for
# ("uboot"): it is the one image a failed write leaves nothing to boot from.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUTDIR=$HERE/output/release

die() { echo "error: $*" >&2; exit 1; }

MODELS=()
SOURCES=0
LEGAL=0
while [ $# -gt 0 ]; do
	case "$1" in
	-h|--help) sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	r1|r3proii) MODELS+=("$1") ;;
	--sources) SOURCES=1 LEGAL=1 ;;
	--legal-info) LEGAL=1 ;;
	*) die "unknown argument: $1 (see --help)" ;;
	esac
	shift
done
[ ${#MODELS[@]} -gt 0 ] || MODELS=(r1 r3proii)
command -v zip >/dev/null || die "zip is needed"
[ $SOURCES = 0 ] || command -v unsquashfs >/dev/null || die "unsquashfs is needed for --sources"

VERSION=$(git -C "$HERE" describe --always --dirty 2>/dev/null || date +%Y%m%d)

# --- packages --------------------------------------------------------------
# Each player gets four zips. A KIND is one of them:
#   full      everything: the system, the recovery, both bootloader images
#   system    the system (kernel, rootfs)
#   recovery  Zee's Recovery (kernel2, rootfs2)
#   uboot     Zee's bootloader, both images
# kind_parts KIND: what flash.sh takes, the default first
kind_parts() {
	case $1 in
	full) echo "all system recovery uboot" ;;
	*) echo "$1" ;;
	esac
}
# kind_dir MODEL KIND: the zip's (and its folder's) name
kind_dir() {
	case $2 in
	full) echo "sonix-$1-$VERSION" ;;
	*) echo "sonix-$1-$2-$VERSION" ;;
	esac
}

# usage_lines KIND PREFIX CMD: the usage lines of the flash scripts
usage_lines() {
	local p=$2 c=$3 q
	# continuation lines: under the descriptions
	q=$p$(printf '%*s' $((3 + ${#c} + 15)) '')
	case $1 in
	full)
		echo "$p   $c               the system and Zee's Recovery"
		echo "$p   $c system        only the system (kernel, rootfs)"
		echo "$p   $c recovery      only the recovery (kernel2, rootfs2)"
		echo "$p   $c uboot         only the bootloader (uboot), with its partition"
		echo "${q}table; refused if the player's partition sizes"
		echo "${q}differ from it"
		;;
	system) echo "$p   $c               the system (kernel, rootfs)" ;;
	recovery) echo "$p   $c               Zee's Recovery (kernel2, rootfs2)" ;;
	uboot)
		echo "$p   $c               the bootloader (uboot), with its partition table;"
		echo "${q}refused if the player's partition sizes differ"
		echo "${q}from it"
		;;
	esac
	echo "$p   $c ... --no-reboot   stay in fastboot afterwards"
}

# --- flash.sh --------------------------------------------------------------
write_flash_sh() { # MODEL NAME FILE KIND
	local parts pat
	parts=$(kind_parts "$4")
	pat=${parts// /|}
	cat >"$3" <<EOF
#!/bin/sh
# Flashes Sonix to a HiBy $2 with fastboot.
#
$(usage_lines "$4" "#" "./flash.sh")
#
# The player has to be in the fastboot of Zee's bootloader: hold Volume down
# while powering it on. fastboot (Android platform-tools) has to be on the
# PATH, or FASTBOOT=/path/to/fastboot.
set -e
cd "\$(dirname "\$0")"
FB=\${FASTBOOT:-fastboot}
WHAT=${parts%% *}
REBOOT=1
for a in "\$@"; do
	case "\$a" in
	$pat) WHAT=\$a ;;
	--no-reboot) REBOOT=0 ;;
	*) echo "usage: \$0 [$pat] [--no-reboot]"; exit 1 ;;
	esac
done

command -v "\$FB" >/dev/null || { echo "fastboot not found: install Android platform-tools"; exit 1; }
if [ -z "\$("\$FB" devices)" ]; then
	echo "No player in fastboot. Hold Volume down while powering it on, then run this again."
	exit 1
fi
product=\$("\$FB" getvar product 2>&1 | sed -n 's/^product: *//p' | tr -d '\r')
if [ "\$product" != "hiby_$1" ]; then
	echo "This is for the HiBy $2 (hiby_$1); the player says '\$product'. Nothing was written."
	exit 1
fi

# flash PARTITION FILE, then give the player a second to clear its busy flag
flash() {
	"\$FB" flash "\$1" "\$2"
	sleep 1
}

if [ "\$WHAT" = all ] || [ "\$WHAT" = system ]; then
	echo "=== system"
	flash kernel kernel-system.xImage
	flash rootfs rootfs-system.squashfs
fi
if [ "\$WHAT" = all ] || [ "\$WHAT" = recovery ]; then
	echo "=== recovery"
	flash kernel2 kernel2-recovery.xImage
	flash rootfs2 rootfs2-recovery.squashfs
fi
if [ "\$WHAT" = uboot ]; then
	echo "=== bootloader"
	flash uboot u-boot-hiby_$1.bin
fi
if [ \$REBOOT = 1 ]; then
	case "\$WHAT" in
	recovery) "\$FB" reboot recovery ;;
	uboot) "\$FB" reboot bootloader ;;
	*) "\$FB" reboot ;;
	esac
fi
echo "done"
EOF
	chmod 0755 "$3"
}

# --- flash.bat (CRLF) ------------------------------------------------------
write_flash_bat() { # MODEL NAME FILE KIND
	local parts p chain=""
	parts=$(kind_parts "$4")
	for p in $parts; do
		chain+="if /i \"%~1\"==\"$p\" (set WHAT=$p) else "
	done
	sed 's/$/\r/' >"$3" <<EOF
@echo off
rem Flashes Sonix to a HiBy $2 with fastboot.
rem
$(usage_lines "$4" "rem" "flash.bat")
rem
rem The player has to be in the fastboot of Zee's bootloader: hold Volume down
rem while powering it on. fastboot.exe (Android platform-tools) has to be in
rem this folder or on the PATH.
setlocal
cd /d "%~dp0"
set WHAT=${parts%% *}
set REBOOT=1
:args
if "%~1"=="" goto argsdone
${chain}if /i "%~1"=="--no-reboot" (set REBOOT=0) else (
	echo usage: flash.bat [${parts// /^|}] [--no-reboot]
	goto fail
)
shift
goto args
:argsdone

where fastboot >nul 2>nul
if errorlevel 1 (
	echo fastboot not found: install Android platform-tools, or put fastboot.exe in this folder.
	goto fail
)
set DEV=
for /f "tokens=1" %%d in ('fastboot devices') do set DEV=%%d
if "%DEV%"=="" (
	echo No player in fastboot. Hold Volume down while powering it on, then run this again.
	goto fail
)
set PRODUCT=
for /f "tokens=2" %%p in ('fastboot getvar product 2^>^&1 ^| findstr /b /c:"product:"') do set PRODUCT=%%p
if not "%PRODUCT%"=="hiby_$1" (
	echo This is for the HiBy $2 ^(hiby_$1^); the player says '%PRODUCT%'. Nothing was written.
	goto fail
)

set DOSYS=0
set DOREC=0
if "%WHAT%"=="all" (set DOSYS=1& set DOREC=1)
if "%WHAT%"=="system" set DOSYS=1
if "%WHAT%"=="recovery" set DOREC=1
if "%DOSYS%"=="1" (
	echo === system
	call :flash kernel kernel-system.xImage || goto fail
	call :flash rootfs rootfs-system.squashfs || goto fail
)
if "%DOREC%"=="1" (
	echo === recovery
	call :flash kernel2 kernel2-recovery.xImage || goto fail
	call :flash rootfs2 rootfs2-recovery.squashfs || goto fail
)
if "%WHAT%"=="uboot" (
	echo === bootloader
	call :flash uboot u-boot-hiby_$1.bin || goto fail
)
if "%REBOOT%"=="1" (
	if "%WHAT%"=="recovery" (fastboot reboot recovery) else if "%WHAT%"=="uboot" (fastboot reboot bootloader) else (fastboot reboot)
)
echo done
pause
exit /b 0

rem flash PARTITION FILE, then give the player a second to clear its busy flag
:flash
fastboot flash %1 %2
if errorlevel 1 exit /b 1
ping -n 2 127.0.0.1 >nul
exit /b 0

:fail
pause
exit /b 1
EOF
}

# --- README.txt (CRLF) -----------------------------------------------------
write_readme() { # MODEL NAME FILE KIND
	local m=$1 n=$2 kind=$4 uboot_cmd
	{
		echo "Sonix for the HiBy $n ($VERSION)"
		echo
		case $kind in full|system)
			echo "  kernel-system.xImage, rootfs-system.squashfs        the system" ;; esac
		case $kind in full|recovery)
			echo "  kernel2-recovery.xImage, rootfs2-recovery.squashfs  Zee's Recovery" ;; esac
		case $kind in full|uboot)
			echo "  u-boot-hiby_$m.bin         Zee's bootloader, with the partition table"
			echo "  u-boot-hiby_$m-cloner.bin  the same, its partition table left blank" ;; esac
		echo
		echo "1. Put the player in fastboot: hold Volume down while powering it on. This"
		echo "   needs Zee's bootloader (Advanced > Install fastboot in Zee's Recovery)."
		echo "2. Connect it over USB and run, from this folder:"
		echo "     Linux / macOS:  ./flash.sh"
		echo "     Windows:        flash.bat   (fastboot.exe in this folder or on the PATH)"
		case $kind in
		full)
			echo "   That flashes the system and Zee's Recovery; \"system\" or \"recovery\""
			echo "   after it flashes only that part."
			uboot_cmd="./flash.sh uboot (flash.bat uboot)"
			;;
		system) echo "   That flashes the system." ;;
		recovery) echo "   That flashes Zee's Recovery." ;;
		uboot)
			echo "   That flashes the bootloader (u-boot-hiby_$m.bin)."
			uboot_cmd="./flash.sh (flash.bat)"
			;;
		esac
		echo "   The script checks the player is a $n before it writes anything."
		if [ -n "${uboot_cmd:-}" ]; then
			if [ "$kind" = uboot ]; then
				echo "3. Careful: a bootloader write that fails leaves the player with"
				echo "   nothing to boot."
			else
				echo "3. To update the bootloader itself: $uboot_cmd."
				echo "   It is not part of the default: a write that fails there leaves the"
				echo "   player with nothing to boot."
			fi
			echo "   It writes the partition table the image carries, the player's stock"
			echo "   layout, over the player's. If the player's partitions are laid out"
			echo "   otherwise, fastboot refuses it and nothing is written (only the name"
			echo "   of the recovery root fs, \"rootfs\" or \"rootfs2\", may differ). To"
			echo "   replace the player's layout on purpose, run"
			echo "     fastboot oem allow-table-update"
			echo "   right before it: that lets the next bootloader write change the"
			echo "   table, once."
			echo "   u-boot-hiby_$m-cloner.bin is the same bootloader with a blank"
			echo "   partition table, for Ingenic's USB boot tool (cloner); flashed with"
			echo "   fastboot (fastboot flash uboot u-boot-hiby_$m-cloner.bin) it keeps"
			echo "   the player's table as it is. The flash scripts do not use it."
		fi
		echo
		echo "Licences: sonix-legal-info-$VERSION.zip, released with this one."
		echo
		echo "fastboot is part of Android platform-tools:"
		echo "https://developer.android.com/tools/releases/platform-tools"
		case $kind in full|system|recovery)
			echo "Flash each pair together: a kernel with its own root fs." ;; esac
	} | sed 's/$/\r/' >"$3"
}

mkdir -p "$OUTDIR"
made=()		# players whose system was packaged (for HiBy's files)
packaged=()
skipped=()
for model in "${MODELS[@]}"; do
	case $model in r1) name=R1 ;; r3proii) name="R3 Pro II" ;; esac
	out=$HERE/output/$model
	sys=("$out/kernel-system.xImage" "$out/rootfs-system.squashfs")
	rec=("$out/kernel2-recovery.xImage" "$out/rootfs2-recovery.squashfs")
	ub=("$out/u-boot-hiby_$model.bin" "$out/u-boot-hiby_$model-cloner.bin")

	# every missing image is reported once; a package missing one is skipped,
	# the others are still made
	declare -A bad=()
	for f in "${sys[@]}" "${rec[@]}" "${ub[@]}"; do
		[ ! -f "$f" ] || continue
		case $f in
		*system*) how="./pack_firmware.sh $model"; bad[system]=1 ;;
		*recovery*) how="./build_recovery.sh $model"; bad[recovery]=1 ;;
		*) how="./build_uboot.sh $model"; bad[uboot]=1 ;;
		esac
		echo "warning: [$model] no ${f#"$HERE"/}: run $how" >&2
	done
	# the bootloader has to carry the partition table, the -cloner one not
	if [ -z "${bad[uboot]:-}" ]; then
		if [ "$(dd if="${ub[0]}" bs=4 skip=$((0x5800 / 4)) count=1 status=none)" != nand ]; then
			echo "warning: [$model] ${ub[0]#"$HERE"/} has no partition table: run ./build_uboot.sh $model" >&2
			bad[uboot]=1
		elif [ -n "$(dd if="${ub[1]}" bs=1 skip=$((0x5800)) count=1024 status=none | tr -d '\377' | head -c 1)" ]; then
			echo "warning: [$model] ${ub[1]#"$HERE"/} has a partition table: run ./build_uboot.sh $model" >&2
			bad[uboot]=1
		fi
	fi

	for kind in full system recovery uboot; do
		case $kind in
		full) files=("${sys[@]}" "${rec[@]}" "${ub[@]}"); [ ${#bad[@]} = 0 ] || files=() ;;
		system) files=("${sys[@]}"); [ -z "${bad[system]:-}" ] || files=() ;;
		recovery) files=("${rec[@]}"); [ -z "${bad[recovery]:-}" ] || files=() ;;
		uboot) files=("${ub[@]}"); [ -z "${bad[uboot]:-}" ] || files=() ;;
		esac
		dir=$(kind_dir "$model" "$kind")
		if [ ${#files[@]} = 0 ]; then
			echo "warning: [$model] $dir.zip skipped" >&2
			skipped+=("$dir")
			continue
		fi
		stage=$HERE/build/release/$dir
		rm -rf "$stage"
		mkdir -p "$stage"
		cp "${files[@]}" "$stage/"
		write_flash_sh "$model" "$name" "$stage/flash.sh" "$kind"
		write_flash_bat "$model" "$name" "$stage/flash.bat" "$kind"
		write_readme "$model" "$name" "$stage/README.txt" "$kind"

		zip=$OUTDIR/$dir.zip
		rm -f "$zip"
		(cd "$stage" && zip -q -r -X -D "$zip" .)
		echo "-> ${zip#"$HERE"/} ($(stat -c %s "$zip") bytes)"
		packaged+=("$dir")
	done
	[ -n "${bad[system]:-}" ] || made+=("$model")
	unset bad
done

# --- legal-info ------------------------------------------------------------
BR_OUT=$HERE/build/buildroot-out
BR_REC_OUT=$HERE/build/buildroot-recovery-out

if [ $LEGAL = 1 ]; then
	echo
	echo "=== legal-info (firmware root fs)"
	"$HERE/build_rootfs.sh" legal-info >"$HERE/build/legal-info.log" 2>&1 ||
		die "./build_rootfs.sh legal-info failed: see build/legal-info.log"
	echo "=== legal-info (recovery root fs)"
	"$HERE/build_rootfs.sh" --recovery legal-info >"$HERE/build/legal-info-recovery.log" 2>&1 ||
		die "./build_rootfs.sh --recovery legal-info failed: see build/legal-info-recovery.log"
	grep -h '^WARNING\|^ERROR' "$HERE/build/legal-info.log" "$HERE/build/legal-info-recovery.log" |
		grep -v 'Buildroot source code has not been saved\|no hash file for' | sort -u | sed 's/^/legal-info: /' >&2 || true
fi

# copy_legal_info SRC DEST: legal-info without the sources
copy_legal_info() {
	mkdir -p "$2"
	cp -a "$1"/README "$1"/buildroot.config "$1"/manifest.csv "$1"/host-manifest.csv \
		"$1"/licenses "$1"/host-licenses "$2/"
}

# kernel_version: kernel/'s VERSION.PATCHLEVEL (6.18, 7.3, ...)
kernel_version() {
	sed -n 's/^VERSION = //p; s/^PATCHLEVEL = //p' "$HERE/kernel/Makefile" | paste -sd.
}

write_legal_readme() { # FILE
	sed 's/$/\r/' >"$1" <<EOF
Sonix ($VERSION): licences

The firmware for the HiBy R1 and R3 Pro II is made of:

  the system root fs      Buildroot: buildroot-firmware/
  Zee's Recovery root fs  Buildroot: buildroot-recovery/
                          manifest.csv lists each package on the player, its
                          version, licence and where its source comes from;
                          licenses/ holds the licence texts. host-* are the
                          tools that build it, which are not on the player.
  the Linux $(kernel_version) kernel   GPL-2.0 (linux/)
  U-Boot                  GPL-2.0+ (u-boot/)
  Sonix Player            GPL-3.0 (in the manifests: sonix-player)
  Zee's Recovery          GPL-2.0 (in the manifests: zees-recovery)
  sonix-tree              GPL-2.0 (sonix-tree/LICENSE.md): the build

and a few files of HiBy's stock firmware, which have no source and are not
under any of these licences: the AIC8800's Wi-Fi and Bluetooth firmware, the
Broadcom Bluetooth patch files and Wi-Fi nvram files (lib/firmware/), and
the R3 Pro II's HBC3000 configuration (lib/firmware/hbc3000.fw).

The sources of all of it are released as sonix-sources-$VERSION/.
EOF
}

if [ $LEGAL = 1 ]; then
	legal=sonix-legal-info-$VERSION
	lstage=$HERE/build/release/$legal
	rm -rf "$lstage"
	mkdir -p "$lstage/linux/LICENSES/preferred" "$lstage/linux/LICENSES/exceptions" "$lstage/u-boot" "$lstage/sonix-tree"
	copy_legal_info "$BR_OUT/legal-info" "$lstage/buildroot-firmware"
	copy_legal_info "$BR_REC_OUT/legal-info" "$lstage/buildroot-recovery"
	cp "$HERE/kernel/COPYING" "$lstage/linux/"
	cp "$HERE/kernel/LICENSES/preferred/GPL-2.0" "$lstage/linux/LICENSES/preferred/"
	cp "$HERE/kernel/LICENSES/exceptions/Linux-syscall-note" "$lstage/linux/LICENSES/exceptions/"
	cp -a "$HERE/uboot/Licenses" "$lstage/u-boot/"
	cp "$HERE/LICENSE.md" "$lstage/sonix-tree/"
	write_legal_readme "$lstage/README.txt"
	zip=$OUTDIR/$legal.zip
	rm -f "$zip"
	(cd "$HERE/build/release" && zip -q -r -X "$zip" "$legal")
	echo "-> ${zip#"$HERE"/} ($(stat -c %s "$zip") bytes)"
fi

# --- sources ---------------------------------------------------------------
# copy_sources SRC DEST: legal-info whole, as hard links, without the local
# packages' sources (their SOURCE SITE is a folder here)
copy_sources() {
	local manifest dir sub
	cp -al "$1" "$2"
	for manifest in manifest.csv host-manifest.csv; do
		case $manifest in manifest.csv) sub=sources ;; *) sub=host-sources ;; esac
		awk -F'","' 'NR > 1 && $6 ~ /^\// { sub(/^"/, "", $1); print $1 "-" $2 }' "$1/$manifest" |
		while read -r dir; do
			rm -rf "${2:?}/$sub/$dir"
			grep -v "  $sub/$dir/" "$2/legal-info.sha256" >"$2/legal-info.sha256.new" || true
			mv "$2/legal-info.sha256.new" "$2/legal-info.sha256"
			echo "    $sub/$dir: left out (in sonix-tree/)"
		done
	done
}

write_sources_readme() { # FILE
	sed 's/$/\r/' >"$1" <<EOF
Sonix ($VERSION): sources

sonix-tree/   sonix-tree and its submodules, one archive each. Unpacked in
              this folder they make sonix-tree/ whole:
                for f in sonix-tree/*.tar.gz; do tar xzf "\$f"; done
              README.md there says how to build. The build needs the stock
              firmware of the player (original_firmware/), for the few files
              of it that have no source (see the legal-info zip).
buildroot/    the Buildroot release the root fs are built with, and the
              sources of every package in them as Buildroot collects them
              ("make legal-info"): firmware/ for the system root fs,
              recovery/ for Zee's Recovery's. sources/ is what is on the
              player, host-sources/ the tools that build it. Put the
              archives in build/br-dl/<package>/ and the build does not
              download them. The packages of sonix-tree itself
              (sonix-player, zees-recovery, sonix-bt-uart-setup) are in
              sonix-tree/.
The kernel and U-Boot are built with the distribution's mips-linux-gnu-gcc
where there is one, else with Buildroot's GCC (mips_toolchain.sh).
EOF
}

if [ $SOURCES = 1 ]; then
	echo
	echo "=== sources"
	src=sonix-sources-$VERSION
	sstage=$OUTDIR/$src
	rm -rf "$sstage"
	mkdir -p "$sstage/sonix-tree" "$sstage/buildroot"

	# sonix-tree and every submodule, from git
	for path in . $(git -C "$HERE" submodule --quiet foreach --recursive 'echo $displaypath'); do
		repo=$HERE/$path
		# the working tree's tracked files, uncommitted changes included
		ref=$(git -C "$repo" stash create) || die "$path: git stash create failed"
		[ -n "$ref" ] || ref=HEAD
		[ "$ref" = HEAD ] || echo "    $path: uncommitted changes included" >&2
		case $path in .) name=sonix-tree prefix=sonix-tree/ ;; *) name=${path//\//-} prefix=sonix-tree/$path/ ;; esac
		git -C "$repo" archive --format=tar.gz --prefix="$prefix" -o "$sstage/sonix-tree/$name.tar.gz" "$ref"
		echo "    sonix-tree/$name.tar.gz"
	done

	br_version=$(sed -n 's/^BR_VERSION=//p' "$HERE/build_rootfs.sh")
	ln "$HERE/build/br-dl/buildroot-$br_version.tar.xz" "$sstage/buildroot/" ||
		die "no build/br-dl/buildroot-$br_version.tar.xz: run ./build_rootfs.sh"
	copy_sources "$BR_OUT/legal-info" "$sstage/buildroot/firmware"
	copy_sources "$BR_REC_OUT/legal-info" "$sstage/buildroot/recovery"
	# the recovery's packages are mostly the firmware's: the same file once on
	# disk
	(cd "$sstage/buildroot/recovery" && find sources host-sources -type f) | while read -r f; do
		a=$sstage/buildroot/firmware/$f b=$sstage/buildroot/recovery/$f
		if [ -f "$a" ] && cmp -s "$a" "$b"; then ln -f "$a" "$b"; fi
	done
	write_sources_readme "$sstage/README.txt"
	rm -f "$OUTDIR/$src.tar" "$OUTDIR/$src.tar.bz2"
	echo "-> ${sstage#"$HERE"/}/ ($(du -sb "$sstage" | cut -f1) bytes)"

	# HiBy's files, out of the packaged system root fs of each player
	echo
	echo "=== HiBy's files"
	packer=$HERE/sonix-player/sonix-packer/sonix_firmware_packer.sh
	eval "$(sed -n '/^STOCK_FILES=(/,/^)/p' "$packer")"
	[ ${#STOCK_FILES[@]} -gt 0 ] || die "no STOCK_FILES in $packer"
	hiby=sonix-hiby-files-$VERSION
	hstage=$HERE/build/release/$hiby
	rm -rf "$hstage"
	mkdir -p "$hstage"
	hmade=()
	for model in "${made[@]}"; do
		sq=$HERE/build/release/squashfs-$model
		rm -rf "$sq"
		unsquashfs -q -d "$sq" "$HERE/output/$model/rootfs-system.squashfs" lib/firmware >/dev/null
		n=0
		for pattern in "${STOCK_FILES[@]}" lib/firmware/hbc3000.fw; do
			for f in "$sq"/$pattern; do
				[ -e "$f" ] || continue
				rel=${f#"$sq"/}
				mkdir -p "$hstage/$model/$(dirname "$rel")"
				cp -a "$f" "$hstage/$model/$rel"
				n=$((n + 1))
			done
		done
		rm -rf "$sq"
		stock=$(compgen -G "$HERE/original_firmware/$model(*).upt" || compgen -G "$HERE/original_firmware/$model.upt" || true)
		stock=$(basename "${stock%%$'\n'*}" 2>/dev/null || true)
		echo "    $model: $n files (stock firmware: ${stock:-?})"
		echo "$model: ${stock:-?}" >>"$hstage/from.txt"
		hmade+=("$model")
	done
	if [ ${#hmade[@]} -gt 0 ]; then
		sed 's/$/\r/' >"$hstage/README.txt" <<EOF
Sonix ($VERSION): HiBy's files

The files of HiBy's stock firmware that the Sonix images carry, as they are
in it, per player (from.txt names the stock firmware). They have no source
and are not under the licences of the rest of Sonix; the build copies them
from the stock firmware the player shipped with (sonix-tree's
original_firmware/).

  lib/firmware/aic8800d40_sdio_fw/  the AIC8800's Wi-Fi and Bluetooth
                                    firmware and configuration (R1)
  lib/firmware/bt_bcm/              the Broadcom Bluetooth patch files
  lib/firmware/wifi_bcm/nvram_*.txt the Broadcom Wi-Fi module's nvram
  lib/firmware/hbc3000.fw           the HBC3000's FPGA configuration
                                    (R3 Pro II), out of HiBy's
                                    sa_sound_hbc3000.ko
EOF
		zip=$OUTDIR/$hiby.zip
		rm -f "$zip"
		(cd "$HERE/build/release" && zip -q -r -X "$zip" "$hiby")
		echo "-> ${zip#"$HERE"/} ($(stat -c %s "$zip") bytes)"
	else
		echo "warning: no player packaged: no HiBy files zip" >&2
	fi
fi

echo
echo "packaged: ${packaged[*]:-none}"
if [ ${#skipped[@]} -gt 0 ]; then
	echo "SKIPPED (images missing, see the warnings above): ${skipped[*]}" >&2
	exit 1
fi
