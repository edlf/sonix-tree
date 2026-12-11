#!/bin/sh
# Runs on the finished target tree before the rootfs image is made.
# $1: the target directory.
set -e
TARGET_DIR="$1"

# Start scripts Buildroot's packages install that the firmware does not want
# run at boot. The stock firmware ran none of these: no system log daemons, no
# ntpd or crond (the player sets the clock with ntpdate itself), and
# bluetoothd is started by the player when Bluetooth is switched on, not
# unconditionally.
for s in S01syslogd S02klogd S49ntp S50crond S40bluetoothd; do
	rm -f "$TARGET_DIR/etc/init.d/$s"
done

# Mount points. The root is a read-only squashfs, so whatever mounts here
# cannot make its own directory: /usr/data is where S21mount_ubifs puts the
# userdata partition (and /data links to it), /mnt/sd_0 is where the player
# mounts the microSD card, /mnt/udisk_0/disk_1 the stock USB-disk mount.
mkdir -p "$TARGET_DIR/usr/data" "$TARGET_DIR/mnt/sd_0" "$TARGET_DIR/mnt/udisk_0/disk_1"
ln -sfn usr/data "$TARGET_DIR/data"

# Bluetooth state on the writable data partition: bluetoothd keeps pairings and
# link keys in /var/lib/bluetooth, bluealsa per-device volume in
# /var/lib/bluealsa, and /var is part of the read-only root. Without these the
# headphones had to be paired again after every boot. The player creates the
# two directories before it starts the daemons (bluetooth.c).
rm -rf "$TARGET_DIR/var/lib/bluetooth" "$TARGET_DIR/var/lib/bluealsa"
ln -sfn /usr/data/bluetooth "$TARGET_DIR/var/lib/bluetooth"
ln -sfn /usr/data/bluealsa "$TARGET_DIR/var/lib/bluealsa"

# The time zone lives on the writable data partition, as on the stock
# firmware, so it can be set on a read-only root.
ln -sfn /usr/data/localtime "$TARGET_DIR/etc/localtime"

# The overlay's scripts, whatever mode git checked them out with.
chmod 0755 "$TARGET_DIR"/etc/init.d/S* "$TARGET_DIR"/etc/init.d/adb/S* \
	"$TARGET_DIR"/etc/mass_storage_*.sh "$TARGET_DIR"/sbin/usb_adb_enable.sh \
	"$TARGET_DIR"/usr/bin/adb_reboot_prepare.sh "$TARGET_DIR"/usr/bin/aic_radio.sh \
	"$TARGET_DIR"/usr/bin/bootmode.sh \
	"$TARGET_DIR"/usr/bin/mount_ubifs.sh "$TARGET_DIR"/usr/bin/recovery_all.sh \
	"$TARGET_DIR"/usr/bin/shairport_off.sh "$TARGET_DIR"/usr/bin/wifi_mac.sh

# Tools that come with libraries the player's daemons need, and that nothing
# on the device runs: glib's GObject-introspection compilers (and the library
# only they use), pcre2's grep and test programs (and the POSIX wrapper only
# pcre2test uses). About 1 MB the root fs partition has no room for.
rm -f "$TARGET_DIR"/usr/bin/gi-compile-repository \
	"$TARGET_DIR"/usr/bin/gi-decompile-typelib \
	"$TARGET_DIR"/usr/bin/gi-inspect-typelib \
	"$TARGET_DIR"/usr/lib/libgirepository-2.0.so* \
	"$TARGET_DIR"/usr/bin/pcre2grep "$TARGET_DIR"/usr/bin/pcre2test \
	"$TARGET_DIR"/usr/lib/libpcre2-posix.so*

# exfatprogs is here for fsck.exfat alone (the player runs it on a card left
# dirty, as it does fsck.fat on a FAT one); nothing on the device makes,
# relabels or images an exFAT volume.
rm -f "$TARGET_DIR"/usr/sbin/mkfs.exfat "$TARGET_DIR"/usr/sbin/tune.exfat \
	"$TARGET_DIR"/usr/sbin/exfatlabel "$TARGET_DIR"/usr/sbin/dump.exfat \
	"$TARGET_DIR"/usr/sbin/exfat2img

# Installed with the toolchain or as other packages' dependencies, and used by
# nothing on the device (no program links or runs them):
#   libstdc++     the player links it statically; nothing else is C++
#   zoneinfo      tzdata (BR2_TARGET_TZ_INFO): the player sets TZ from its own
#                 rules (src/system/device/tzrules.c)
#   libevent      ntp's dependency; ntpdate does not link it
#   aserver       alsa-lib's ALSA server
#   sqlite3       SQLite's shell, 1.6 MB with its own copy of SQLite; the
#                 player links libsqlite3
rm -rf "$TARGET_DIR"/usr/lib/libstdc++.so* "$TARGET_DIR"/usr/share/zoneinfo \
	"$TARGET_DIR"/usr/lib/libevent*.so* "$TARGET_DIR"/usr/bin/aserver \
	"$TARGET_DIR"/usr/bin/sqlite3

# BusyBox's I2C applets are off (busybox.fragment), but Buildroot's target
# tree is incremental: links an earlier BusyBox installed stay unless removed.
rm -f "$TARGET_DIR"/usr/sbin/i2cget "$TARGET_DIR"/usr/sbin/i2cset \
	"$TARGET_DIR"/usr/sbin/i2cdump "$TARGET_DIR"/usr/sbin/i2cdetect \
	"$TARGET_DIR"/usr/sbin/i2ctransfer
