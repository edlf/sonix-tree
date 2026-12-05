#!/bin/bash
# Puts what is flashed to a player into one zip per player, with the scripts
# that flash it, for Linux/macOS (flash.sh) and Windows (flash.bat):
#
#   ./package_release.sh                 r1 and r3proii
#   ./package_release.sh r3proii         only the ones named
#
# output/release/sonix-<model>-<version>.zip, holding sonix-<model>-<version>/:
#   kernel-system.xImage       the system: the 6.6 kernel   -> kernel
#   rootfs-system.squashfs     the system root fs           -> rootfs
#   kernel2-recovery.xImage    Zee's Recovery: the kernel   -> kernel2
#   rootfs2-recovery.squashfs  Zee's Recovery: its root fs  -> rootfs2
#   u-boot-hiby_<model>.bin    Zee's bootloader (SPL + U-Boot, blank
#                              partition table: the player keeps its own)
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
while [ $# -gt 0 ]; do
	case "$1" in
	-h|--help) sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	r1|r3proii) MODELS+=("$1") ;;
	*) die "unknown argument: $1 (see --help)" ;;
	esac
	shift
done
[ ${#MODELS[@]} -gt 0 ] || MODELS=(r1 r3proii)
command -v zip >/dev/null || die "zip is needed"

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
#   ./flash.sh uboot         only the bootloader (uboot); keeps the player's
#                            partition table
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
rem   flash.bat uboot         only the bootloader (uboot); keeps the player's
rem                           partition table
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
   player with nothing to boot. It keeps the player's partition table.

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

echo
echo "packaged: ${made[*]:-none}"
if [ ${#skipped[@]} -gt 0 ]; then
	echo "SKIPPED (images missing, see the warnings above): ${skipped[*]}" >&2
	exit 1
fi
