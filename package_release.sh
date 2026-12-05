#!/bin/bash
# Puts what is flashed to a player into one zip per player, with the scripts
# that flash it, for Linux/macOS (flash.sh) and Windows (flash.bat):
#
#   ./package_release.sh                 r1 and r3proii
#   ./package_release.sh r3proii         only the ones named
#   ./package_release.sh --legal-info ...  also the licences zip (below)
#   ./package_release.sh --sources ...   also the sources, and HiBy's files
#                                        (and the licences zip)
#
# output/release/sonix-<model>-<version>.zip, holding sonix-<model>-<version>/:
#   kernel-system.xImage       the system: the 6.6 kernel   -> kernel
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
#   flash.sh, flash.bat        flash the system and recovery, or "system" /
#                              "recovery" / "uboot" only
#   README.txt                 how
#
# The images come from ./pack_firmware.sh (output/<model>/kernel-6.6/),
# ./build_recovery.sh and ./build_uboot.sh (output/<model>/); build them
# first. A player with an image missing is skipped, with a warning naming the
# script to run: the others are still packaged, and the script ends with the
# list of skipped players and exit status 1. <version> is
# sonix-tree's `git describe`.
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

# --- flash.sh --------------------------------------------------------------
write_flash_sh() { # MODEL NAME FILE
	cat >"$3" <<EOF
#!/bin/sh
# Flashes Sonix to a HiBy $2 with fastboot.
#
#   ./flash.sh               the system and Zee's Recovery
#   ./flash.sh system        only the system (kernel, rootfs)
#   ./flash.sh recovery      only the recovery (kernel2, rootfs2)
#   ./flash.sh uboot         only the bootloader (uboot), with its partition
#                            table; refused if the player's partition sizes
#                            differ from it
#   ./flash.sh ... --no-reboot   stay in fastboot afterwards
#
# The player has to be in the fastboot of Zee's bootloader: hold Volume down
# while powering it on. fastboot (Android platform-tools) has to be on the
# PATH, or FASTBOOT=/path/to/fastboot.
set -e
cd "\$(dirname "\$0")"
FB=\${FASTBOOT:-fastboot}
WHAT=all
REBOOT=1
for a in "\$@"; do
	case "\$a" in
	all|system|recovery|uboot) WHAT=\$a ;;
	--no-reboot) REBOOT=0 ;;
	*) echo "usage: \$0 [all|system|recovery|uboot] [--no-reboot]"; exit 1 ;;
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
write_flash_bat() { # MODEL NAME FILE
	sed 's/$/\r/' >"$3" <<EOF
@echo off
rem Flashes Sonix to a HiBy $2 with fastboot.
rem
rem   flash.bat               the system and Zee's Recovery
rem   flash.bat system        only the system (kernel, rootfs)
rem   flash.bat recovery      only the recovery (kernel2, rootfs2)
rem   flash.bat uboot         only the bootloader (uboot), with its partition
rem                           table; refused if the player's partition sizes
rem                           differ from it
rem   flash.bat ... --no-reboot   stay in fastboot afterwards
rem
rem The player has to be in the fastboot of Zee's bootloader: hold Volume down
rem while powering it on. fastboot.exe (Android platform-tools) has to be in
rem this folder or on the PATH.
setlocal
cd /d "%~dp0"
set WHAT=all
set REBOOT=1
:args
if "%~1"=="" goto argsdone
if /i "%~1"=="all" (set WHAT=all) else if /i "%~1"=="system" (set WHAT=system) else if /i "%~1"=="recovery" (set WHAT=recovery) else if /i "%~1"=="uboot" (set WHAT=uboot) else if /i "%~1"=="--no-reboot" (set REBOOT=0) else (
	echo usage: flash.bat [all^|system^|recovery^|uboot] [--no-reboot]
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

write_readme() { # MODEL NAME FILE
	sed 's/$/\r/' >"$3" <<EOF
Sonix for the HiBy $2 ($VERSION)

  kernel-system.xImage, rootfs-system.squashfs      the system
  kernel2-recovery.xImage, rootfs2-recovery.squashfs  Zee's Recovery
  u-boot-hiby_$1.bin                                Zee's bootloader

1. Put the player in fastboot: hold Volume down while powering it on. This
   needs Zee's bootloader (Advanced > Install fastboot in Zee's Recovery).
2. Connect it over USB and run, from this folder:
     Linux / macOS:  ./flash.sh
     Windows:        flash.bat   (fastboot.exe in this folder or on the PATH)
   "system" or "recovery" after it flashes only that part. The script checks
   the player is a $2 before it writes anything.
3. To update the bootloader itself: ./flash.sh uboot (flash.bat uboot).
   It is not part of the default: a write that fails there leaves the
   player with nothing to boot. It writes the partition table the image
   carries, the player's stock layout, over the player's. If the player's
   partitions are laid out otherwise, fastboot refuses it and nothing is
   written (only the name of the recovery root fs, "rootfs" or "rootfs2",
   may differ). To replace the player's layout on purpose, run
     fastboot oem allow-table-update
   right before it: that lets the next bootloader write change the table,
   once.

Licences: sonix-legal-info-$VERSION.zip, released with this one.

fastboot is part of Android platform-tools:
https://developer.android.com/tools/releases/platform-tools
Flash each pair together: a kernel with its own root fs.
EOF
}

mkdir -p "$OUTDIR"
made=()
skipped=()
for model in "${MODELS[@]}"; do
	case $model in r1) name=R1 ;; r3proii) name="R3 Pro II" ;; esac
	k66=$HERE/output/$model/kernel-6.6
	files=("$k66/kernel-system.xImage" "$k66/rootfs-system.squashfs"
		"$HERE/output/$model/kernel2-recovery.xImage" "$HERE/output/$model/rootfs2-recovery.squashfs"
		"$HERE/output/$model/u-boot-hiby_$model.bin")
	# every missing image is reported, then the player is skipped: the others
	# are still packaged
	missing=0
	for i in "${!files[@]}"; do
		f=${files[$i]}
		[ ! -f "$f" ] || continue
		case $i in
		0|1) how="./pack_firmware.sh $model" ;;
		2|3) how="./build_recovery.sh $model" ;;
		4) how="./build_uboot.sh $model" ;;
		esac
		echo "warning: [$model] no ${f#"$HERE"/}: run $how" >&2
		missing=1
	done
	# the bootloader has to carry the partition table (an image from before
	# the -cloner rename has it blank)
	if [ $missing = 0 ] && [ "$(dd if="${files[4]}" bs=4 skip=$((0x5800 / 4)) count=1 status=none)" != nand ]; then
		echo "warning: [$model] ${files[4]#"$HERE"/} has no partition table: run ./build_uboot.sh $model" >&2
		missing=1
	fi
	if [ $missing = 1 ]; then
		echo "warning: [$model] skipped" >&2
		skipped+=("$model")
		continue
	fi

	dir=sonix-$model-$VERSION
	stage=$HERE/build/release/$dir
	rm -rf "$stage"
	mkdir -p "$stage"
	cp "${files[@]}" "$stage/"
	write_flash_sh "$model" "$name" "$stage/flash.sh"
	write_flash_bat "$model" "$name" "$stage/flash.bat"
	write_readme "$model" "$name" "$stage/README.txt"

	zip=$OUTDIR/$dir.zip
	rm -f "$zip"
	(cd "$HERE/build/release" && zip -q -r -X "$zip" "$dir")
	echo "-> ${zip#"$HERE"/} ($(stat -c %s "$zip") bytes)"
	made+=("$model")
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
  the Linux 6.6 kernel    GPL-2.0 (linux/)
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
(Ubuntu's gcc-mips-linux-gnu).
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
		unsquashfs -q -d "$sq" "$HERE/output/$model/kernel-6.6/rootfs-system.squashfs" lib/firmware >/dev/null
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
echo "packaged: ${made[*]:-none}"
if [ ${#skipped[@]} -gt 0 ]; then
	echo "SKIPPED (images missing, see the warnings above): ${skipped[*]}" >&2
	exit 1
fi
