#!/bin/bash
# Pulls what is on the player's screen right now over adb, as a PNG.
#
#   ./adb_screenshot.sh [output.png]       (default: screenshot-YYYYmmdd-HHMMSS.png)
#
# adb has to be on in the player's developer options.
#
# The player is asked for the frame: the script creates /tmp/sonix/adbshot on
# the device, the player writes what is on screen to /tmp/sonix/adbshot.png
# (no flash, no card needed), and that is pulled. It cannot simply be read out
# of /dev/fb0: the player flips between two pages there, and the Ingenic driver
# lets read() reach the first page only. That read is kept as the fallback for
# when the player is not running, and only works while page one is on screen.
#
# The device's adbd (android-tools) has no exec-out, so everything goes
# through adb shell and adb pull.
set -euo pipefail

out=${1:-screenshot-$(date +%Y%m%d-%H%M%S).png}

command -v adb >/dev/null || { echo "error: adb not found" >&2; exit 1; }
if ! adb get-state >/dev/null 2>&1; then
	echo "error: no player on adb: turn adb on in Settings > Developer options and plug in USB" >&2
	exit 1
fi

shot=/tmp/sonix/adbshot.png

# Asks the player; waits up to 3 s for the PNG to appear (it is renamed into
# place whole). Prints "ok" or "none".
answer=$(adb shell "
	rm -f $shot
	mkdir -p /tmp/sonix && touch /tmp/sonix/adbshot
	i=0
	while [ \$i -lt 30 ]; do
		[ -f $shot ] && { echo ok; exit 0; }
		sleep 0.1
		i=\$((i + 1))
	done
	rm -f /tmp/sonix/adbshot
	echo none" | tr -d '\r')

if [ "$answer" = ok ]; then
	adb pull $shot "$out" >/dev/null
	adb shell rm -f $shot >/dev/null
	echo "-> $out (from the player)"
	exit 0
fi

# ---------------------------------------------------------------------------
# Fallback: the player did not answer. Straight from /dev/fb0.
# ---------------------------------------------------------------------------
echo "note: the player did not answer (not running, or an older build); reading /dev/fb0" >&2

# One line: virtual size, bits, stride, pan, mode
geom=$(adb shell '
	g=/sys/class/graphics/fb0
	echo "$(cat $g/virtual_size) $(cat $g/bits_per_pixel) $(cat $g/stride 2>/dev/null || echo 0) $(cat $g/pan 2>/dev/null || echo 0,0) $(head -n1 $g/modes 2>/dev/null)"' | tr -d '\r')
read -r vsize bpp stride pan mode <<<"$geom"
vw=${vsize%,*}
xoff=${pan%,*}
yoff=${pan#*,}
if [[ "$mode" =~ ([0-9]+)x([0-9]+) ]]; then
	w=${BASH_REMATCH[1]}
	h=${BASH_REMATCH[2]}
else
	w=$vw
	h=$(( ${vsize#*,} / 2 ))
fi
[ "$stride" -gt 0 ] 2>/dev/null || stride=$(( vw * bpp / 8 ))
if [ "$yoff" -ne 0 ]; then
	echo "error: the screen shows the second framebuffer page, which /dev/fb0 cannot be read at;" >&2
	echo "       update the player (it answers adb screenshots itself) or try again" >&2
	exit 1
fi

tmp=$(mktemp)
remote=/tmp/adb_screenshot.raw
trap 'rm -f "$tmp"; adb shell rm -f $remote >/dev/null 2>&1 || true' EXIT
adb shell "dd if=/dev/fb0 of=$remote bs=$stride count=$h 2>/dev/null"
adb pull $remote "$tmp" >/dev/null

got=$(stat -c %s "$tmp")
want=$(( stride * h ))
if [ "$got" -ne "$want" ]; then
	echo "error: read $got bytes of the frame, expected $want" >&2
	exit 1
fi

# To PNG with nothing but the Python standard library.
python3 - "$tmp" "$out" "$w" "$h" "$bpp" "$stride" "$xoff" <<'EOF'
import struct, sys, zlib
src, out, w, h, bpp, stride, xoff = sys.argv[1], sys.argv[2], *map(int, sys.argv[3:])
data = open(src, "rb").read()
bypp = bpp // 8
rows = []
for y in range(h):
    line = data[y * stride + xoff * bypp:][: w * bypp]
    rgb = bytearray(w * 3)
    if bpp == 16:
        for i, p in enumerate(struct.unpack("<%dH" % w, line)):
            r, g, b = p >> 11, (p >> 5) & 63, p & 31
            rgb[3 * i : 3 * i + 3] = bytes(((r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2)))
    elif bpp == 32:  # BGRA / BGRX in memory
        rgb[0::3], rgb[1::3], rgb[2::3] = line[2::4], line[1::4], line[0::4]
    else:
        sys.exit("error: %d bits per pixel is not handled" % bpp)
    rows.append(b"\x00" + bytes(rgb))
def chunk(tag, body):
    return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF)
open(out, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                      + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b""))
EOF
echo "-> $out (${w}x${h} from /dev/fb0)"
