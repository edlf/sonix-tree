#!/bin/sh
#
# Wi-Fi on the R1's AIC8800, for wlbt-wifi, which sources this file. The chip
# is powered by aic8800_bsp, which r1_wireless_select.sh loads at boot (in
# the background: it leaves /run/r1_wireless_loaded when done). Wi-Fi is its
# driver, aic8800_fdrv, loaded and unloaded here; Bluetooth is Sonix
# Player's. Every step runs under one lock, /run/aic_radio.lock.

AIC_FDRV=/module_driver/aic8800_fdrv.ko
AIC_FDRV_ARGS="disable_5g=1"

# Takes the lock (held until the sourcing shell exits) and waits for the
# boot-time modules.
aic_radio_lock() {
	exec 9>/run/aic_radio.lock || return 1
	flock -x 9 || return 1
	n=0
	while [ ! -f /run/r1_wireless_loaded ]; do
		[ $n -lt 100 ] || return 1
		sleep 0.1
		n=$((n + 1))
	done
	[ "$(cat /run/r1_wireless_loaded)" = ok ] && [ -d /sys/module/aic8800_bsp ]
}

# Loads aic8800_fdrv, waits for wlan0 and gives it its address.
aic_wifi_load() {
	if [ ! -d /sys/module/aic8800_fdrv ]; then
		# shellcheck disable=SC2086
		insmod $AIC_FDRV $AIC_FDRV_ARGS || return 1
	fi
	n=0
	while [ ! -d /sys/class/net/wlan0 ]; do
		[ $n -lt 50 ] || return 1
		sleep 0.1
		n=$((n + 1))
	done
	/usr/bin/wifi_mac.sh wlan0
}

# Stops what uses wlan0 and unloads aic8800_fdrv; the chip stays powered.
aic_wifi_unload() {
	killall udhcpc wpa_supplicant 2>/dev/null
	[ -d /sys/class/net/wlan0 ] && ifconfig wlan0 down
	if [ -d /sys/module/aic8800_fdrv ]; then
		rmmod aic8800_fdrv || return 1
	fi
	rm -f /run/aic_wifi_ready
}
