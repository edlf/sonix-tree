#!/bin/sh
#
# wifi_mac.sh [IFACE] -- gives the Wi-Fi interface (wlan0) its address, the
# same one at every start. Neither player has a burned-in address (no "mac"
# partition), so it is worked out from the SoC's eFuse CHIP_ID the way HiBy's
# own init scripts did: d0:31:10 and the chip ID's first three bytes. Nothing
# is written down for it, and a unit that ran the stock firmware keeps the
# address it had there.
#
# Only when the chip ID cannot be read does it fall back to an address kept in
# /usr/data/macaddr.txt (made random the first time). Also writes the default
# wpa_supplicant configuration on /usr/data when there is none.
#
# Run by wlbt-wifi once the interface is there (through aic_radio.sh on the
# R1's AIC8800).

IFACE=${1:-wlan0}
CHIPID=/proc/jz/efuse/efuse_chip_id
MACFILE=/usr/data/macaddr.txt
WPA_CONF=/usr/data/wpa_supplicant.conf

# A unicast address as aa:bb:cc:dd:ee:ff, from anything with 12 hex digits.
normalize() {
	hex=$(printf '%s' "$1" | tr 'A-F' 'a-f' | tr -cd '0-9a-f')
	[ ${#hex} -eq 12 ] || return 1
	case "$hex" in
	000000000000 | ?[13579bdf]*) return 1 ;;
	esac
	printf '%s\n' "$hex" | sed 's/../&:/g; s/:$//'
}

mac=
if [ -r $CHIPID ]; then
	id=$(sed 's/^[^:]*://' $CHIPID | tr -cd '0-9a-f')
	[ ${#id} -ge 6 ] && mac=$(normalize "d03110$(printf '%s' "$id" | cut -c1-6)")
fi
[ -z "$mac" ] && [ -r $MACFILE ] && mac=$(normalize "$(cat $MACFILE)")
if [ -z "$mac" ]; then
	# 02:...: locally administered, unicast.
	rnd=$(tr -d '\r\n-' </proc/sys/kernel/random/uuid | cut -c1-10)
	mac=$(normalize "02$rnd") || { echo "wifi_mac: no address"; exit 1; }
	printf '%s\n' "$mac" >$MACFILE.tmp && mv -f $MACFILE.tmp $MACFILE
fi

if [ ! -f $WPA_CONF ]; then
	printf 'ctrl_interface=/var/run/wpa_supplicant\nupdate_config=1\ncountry=GB\n' >$WPA_CONF
fi

[ -e /sys/class/net/$IFACE ] || { echo "wifi_mac: no $IFACE"; exit 1; }
if [ "$(cat /sys/class/net/$IFACE/address)" != "$mac" ]; then
	ifconfig $IFACE down
	ifconfig $IFACE hw ether "$mac" || exit 1
fi
echo "wifi_mac: $IFACE $mac"
