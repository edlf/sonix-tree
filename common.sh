# What the scripts of this folder share. Each one sources it right after its
# own "set -euo pipefail":
#
#   . "$(dirname "${BASH_SOURCE[0]}")/common.sh"
#
# It sets
#
#   HERE         this folder, a full path
#   BUILD        build/, everything that is made on the way
#   OUTPUT       output/, the results: output/<model>/ for most
#   ALL_MODELS   the players
#   JOBS         parallel jobs, the CPUs unless --jobs says otherwise
#
# and the functions below. The MIPS compiler is mips_toolchain.sh's.

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BUILD=$HERE/build
OUTPUT=$HERE/output
ALL_MODELS=(r1 r3proii)
JOBS=$(nproc)

# --- messages -----------------------------------------------------------------
die() { echo "error: $*" >&2; exit 1; }
step() { echo; echo "##### $*"; }

# usage: --help, the comment the script starts with (down to its "set -e...")
usage() {
	sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'
	exit 0
}

# logged LOG COMMAND...: runs it with its output in LOG; on failure shows the
# end of that
logged() {
	local log=$1; shift
	if ! "$@" >>"$log" 2>&1; then
		echo "  failed, the end of $log:" >&2
		tail -25 "$log" >&2
		return 1
	fi
}

# --- arguments ----------------------------------------------------------------
is_model() { [[ " ${ALL_MODELS[*]} " == *" $1 "* ]]; }

# jobs_arg "$@": "--jobs N" is what comes next (the caller shifts N away)
jobs_arg() {
	[ $# -ge 2 ] || die "--jobs needs a number"
	JOBS=$2
}

# model_arg ARG: an argument that is none of the script's options is a player,
# added to MODELS, once
model_arg() {
	is_model "$1" || die "unknown argument: $1 (see --help)"
	[[ " ${MODELS[*]-} " == *" $1 "* ]] || MODELS+=("$1")
}

# --- checks -------------------------------------------------------------------
# need_tool COMMAND [NOTE]
need_tool() { command -v "$1" >/dev/null || die "$1 is needed${2:+ $2}"; }

# need_file FILE COMMAND: FILE is what COMMAND makes
need_file() { [ -f "$1" ] || die "no ${1#"$HERE"/}: run $2"; }

# hex_head FILE N: its first N bytes, in hex
hex_head() { head -c "$2" "$1" | od -An -tx1 | tr -d ' \n'; }
is_uimage() { [ "$(hex_head "$1" 4)" = 27051956 ]; }
is_squashfs() { [ "$(hex_head "$1" 4)" = 68737173 ]; }

# built_outside DIR: a source tree that is only built out of tree
built_outside() {
	[ ! -f "$1/.config" ] || die "$1 has a .config: the build is out of tree, run 'make mrproper' there first"
}

# --- things to look up --------------------------------------------------------
# kernel_version: kernel/'s VERSION.PATCHLEVEL
kernel_version() {
	sed -n 's/^VERSION = //p; s/^PATCHLEVEL = //p' "$HERE/kernel/Makefile" | paste -sd.
}

# stock_firmware MODEL: HiBy's firmware for it, original_firmware/<model>(...).upt
# or <model>.upt; nothing (and a failure) when there is none
stock_firmware() {
	local f
	for f in "$HERE/original_firmware/$1("*").upt" "$HERE/original_firmware/$1.upt"; do
		[ ! -f "$f" ] || { echo "$f"; return 0; }
	done
	return 1
}

# has_kernel MODEL: build_kernel.sh has made the player's kernel
has_kernel() {
	[ -f "$OUTPUT/$1/xImage" ] && [ -f "$OUTPUT/$1/module_driver/driver_default_init_script.sh" ]
}

# --- zips and flashing --------------------------------------------------------
# zip_flat ZIP FILE...: a new ZIP with the files side by side
zip_flat() {
	rm -f "$1"
	zip -q -j -X "$@"
}

# fastboot_player: fastboot is there, and a player in it
fastboot_player() {
	need_tool fastboot "(android-tools / platform-tools)"
	[ -n "$(fastboot devices)" ] ||
		die "no player in fastboot: hold Volume down at power-on (Zee's bootloader), then run this again"
}

# flash PARTITION FILE, then give the player a second to clear its busy flag
flash() {
	fastboot flash "$1" "$2"
	sleep 1
}
