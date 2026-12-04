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
#   flash.sh, flash.bat        flash all of it, or "system" / "recovery" only
#   README.txt                 how
#
# The images come from ./pack_firmware.sh (output/<model>/kernel-6.6/) and
# ./build_recovery.sh (output/<model>/); build them first. <version> is
# sonix-tree's `git describe`.
#
# The flash scripts need fastboot (Android platform-tools) and the player in
# the fastboot of Zee's bootloader. They check that the player is the one the
# images are for (fastboot's "product": hiby_r1 / hiby_r3proii) before
# writing anything.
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
#   ./flash.sh ... --no-reboot   stay in fastboot afterwards
#
# The player has to be in the fastboot of Zee's bootloader: hold Play/Pause
# while powering it on. fastboot (Android platform-tools) has to be on the
# PATH, or FASTBOOT=/path/to/fastboot.
set -e
cd "\$(dirname "\$0")"
FB=\${FASTBOOT:-fastboot}
WHAT=all
REBOOT=1
for a in "\$@"; do
	case "\$a" in
	all|system|recovery) WHAT=\$a ;;
	--no-reboot) REBOOT=0 ;;
	*) echo "usage: \$0 [all|system|recovery] [--no-reboot]"; exit 1 ;;
	esac
done

command -v "\$FB" >/dev/null || { echo "fastboot not found: install Android platform-tools"; exit 1; }
if [ -z "\$("\$FB" devices)" ]; then
	echo "No player in fastboot. Hold Play/Pause while powering it on, then run this again."
	exit 1
fi
product=\$("\$FB" getvar product 2>&1 | sed -n 's/^product: *//p' | tr -d '\r')
if [ "\$product" != "hiby_$1" ]; then
	echo "This is for the HiBy $2 (hiby_$1); the player says '\$product'. Nothing was written."
	exit 1
fi

if [ "\$WHAT" != recovery ]; then
	echo "=== system"
	"\$FB" flash kernel kernel-system.xImage
	"\$FB" flash rootfs rootfs-system.squashfs
fi
if [ "\$WHAT" != system ]; then
	echo "=== recovery"
	"\$FB" flash kernel2 kernel2-recovery.xImage
	"\$FB" flash rootfs2 rootfs2-recovery.squashfs
fi
if [ \$REBOOT = 1 ]; then
	if [ "\$WHAT" = recovery ]; then "\$FB" reboot recovery; else "\$FB" reboot; fi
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
rem   flash.bat ... --no-reboot   stay in fastboot afterwards
rem
rem The player has to be in the fastboot of Zee's bootloader: hold Play/Pause
rem while powering it on. fastboot.exe (Android platform-tools) has to be in
rem this folder or on the PATH.
setlocal
cd /d "%~dp0"
set WHAT=all
set REBOOT=1
:args
if "%~1"=="" goto argsdone
if /i "%~1"=="all" (set WHAT=all) else if /i "%~1"=="system" (set WHAT=system) else if /i "%~1"=="recovery" (set WHAT=recovery) else if /i "%~1"=="--no-reboot" (set REBOOT=0) else (
	echo usage: flash.bat [all^|system^|recovery] [--no-reboot]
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
	echo No player in fastboot. Hold Play/Pause while powering it on, then run this again.
	goto fail
)
set PRODUCT=
for /f "tokens=2" %%p in ('fastboot getvar product 2^>^&1 ^| findstr /b /c:"product:"') do set PRODUCT=%%p
if not "%PRODUCT%"=="hiby_$1" (
	echo This is for the HiBy $2 ^(hiby_$1^); the player says '%PRODUCT%'. Nothing was written.
	goto fail
)

if not "%WHAT%"=="recovery" (
	echo === system
	fastboot flash kernel kernel-system.xImage || goto fail
	fastboot flash rootfs rootfs-system.squashfs || goto fail
)
if not "%WHAT%"=="system" (
	echo === recovery
	fastboot flash kernel2 kernel2-recovery.xImage || goto fail
	fastboot flash rootfs2 rootfs2-recovery.squashfs || goto fail
)
if "%REBOOT%"=="1" (
	if "%WHAT%"=="recovery" (fastboot reboot recovery) else (fastboot reboot)
)
echo done
pause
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

1. Put the player in fastboot: hold Play/Pause while powering it on. This
   needs Zee's bootloader (Advanced > Install fastboot in Zee's Recovery).
2. Connect it over USB and run, from this folder:
     Linux / macOS:  ./flash.sh
     Windows:        flash.bat   (fastboot.exe in this folder or on the PATH)
   "system" or "recovery" after it flashes only that part. The script checks
   the player is a $2 before it writes anything.

fastboot is part of Android platform-tools:
https://developer.android.com/tools/releases/platform-tools
Flash each pair together: a kernel with its own root fs.
EOF
}

mkdir -p "$OUTDIR"
for model in "${MODELS[@]}"; do
	case $model in r1) name=R1 ;; r3proii) name="R3 Pro II" ;; esac
	k66=$HERE/output/$model/kernel-6.6
	files=("$k66/kernel-system.xImage" "$k66/rootfs-system.squashfs"
		"$HERE/output/$model/kernel2-recovery.xImage" "$HERE/output/$model/rootfs2-recovery.squashfs")
	for f in "${files[@]:0:2}"; do
		[ -f "$f" ] || die "[$model] no ${f#"$HERE"/}: run ./pack_firmware.sh"
	done
	for f in "${files[@]:2:2}"; do
		[ -f "$f" ] || die "[$model] no ${f#"$HERE"/}: run ./build_recovery.sh $model"
	done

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
done
