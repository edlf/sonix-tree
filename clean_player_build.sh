#!/bin/bash
# Take out of Buildroot's copy of Sonix Player the files the checkout no
# longer has.
#
#   ./clean_player_build.sh [-n] [--rebuild]
#
#   -n          only list what would be removed
#   --rebuild   then run ./build_rootfs.sh sonix-player-rebuild
#
# Buildroot copies a local package into build/buildroot-*out/build/
# sonix-player-custom with `rsync -au`, which has no --delete: a file
# taken out of the checkout (switching from the full branch to the minimal
# one, say: audiobooks, podcasts, ebooks, streaming, webcgi...) stays in
# that copy, and the Makefile, which builds every src/**/*.c it finds,
# goes on compiling it against headers and code that are gone.
#
# This removes from the copy each file that is not in the checkout, with
# the same exclusions as SONIX_PLAYER_OVERRIDE_SRCDIR_RSYNC_EXCLUSIONS
# (buildroot/package/sonix-player/sonix-player.mk), so what the build makes
# there (build_target/, build_gen/, the lvgl link) is kept and only
# recompiled where it has to be. The linked programs are removed too: with
# fewer objects and none of them newer, make would otherwise not relink
# them, and the old player, audiobooks and all, would be installed again.
set -e

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC=$HERE/sonix-player/sonix-player
DRY=
REBUILD=

for a in "$@"; do
	case "$a" in
	-n|--dry-run) DRY=1 ;;
	--rebuild) REBUILD=1 ;;
	-h|--help) sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	*) echo "error: unknown option $a" >&2; exit 1 ;;
	esac
done

[ -f "$SRC/Makefile" ] || { echo "error: no checkout at $SRC" >&2; exit 1; }

# What the .mk keeps out of the copy, what Buildroot keeps out of every
# copy (RSYNC_VCS_EXCLUSIONS), and what Buildroot and the package's hooks
# put there themselves.
EXCLUDES=(
	--exclude /lvgl --exclude /tmp
	--exclude /build_host --exclude /build_target --exclude /build_gen
	--exclude /sonix_player --exclude /sonix_player_debug --exclude /sonix_player_host
	--exclude /sonix_launch --exclude /sonix_logo --exclude /sonix_webcgi
	--exclude /compile_commands.json
	--exclude /streaming-keys.key
	--exclude .svn --exclude .git --exclude .hg --exclude .bzr --exclude CVS
	--exclude '/.stamp_*' --exclude '/.files-list*' --exclude /LICENSE
)

found=
for B in "$HERE"/build/buildroot-*out/build/sonix-player-custom; do
	[ -d "$B" ] || continue
	found=1
	echo "== ${B#$HERE/}"

	# --existing with --ignore-existing copies nothing: rsync only deletes.
	stale=$(rsync -r --delete --existing --ignore-existing --dry-run \
		--out-format='%n' "${EXCLUDES[@]}" "$SRC/" "$B/" |
		sed -n 's/^deleting //p')
	if [ -z "$stale" ]; then
		echo "   nothing stale"
		continue
	fi
	echo "$stale" | sed 's/^/   /'
	echo "   ($(echo "$stale" | grep -vc '/$') files)"
	[ -n "$DRY" ] && continue

	rsync -r --delete --existing --ignore-existing \
		"${EXCLUDES[@]}" "$SRC/" "$B/"

	# Objects and dependency files of the sources that went, and the
	# programs, to be relinked.
	echo "$stale" | sed -n 's|^src/\(.*\)\.c\(pp\)\{0,1\}$|\1|p' | while read -r f; do
		rm -f "$B/build_target/$f.o" "$B/build_target/$f.d" \
			"$B/build_host/$f.o" "$B/build_host/$f.d"
	done
	rm -f "$B/sonix_player" "$B/sonix_player_debug" "$B/sonix_player_host" \
		"$B/sonix_launch" "$B/sonix_logo" "$B/sonix_webcgi"
done

[ -n "$found" ] || echo "no Buildroot copy of the player: nothing to clean"

if [ -n "$REBUILD" ] && [ -z "$DRY" ]; then
	exec "$HERE/build_rootfs.sh" sonix-player-rebuild
fi
