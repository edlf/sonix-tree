#!/bin/sh
# Runs on the finished target tree of the recovery's root fs
# (sonix_recovery_defconfig) before the tarball is made. $1: the target
# directory.
set -e
TARGET_DIR="$1"

# No log daemons (the app logs to /tmp/zees_recovery.log), no crond.
rm -f "$TARGET_DIR/etc/init.d/S01syslogd" "$TARGET_DIR/etc/init.d/S02klogd" "$TARGET_DIR/etc/init.d/S50crond"

# The root is a read-only squashfs: the mount points have to be there.
# /usr/data is userdata's (S21userdata), and /data links to it, as on the
# main system.
mkdir -p "$TARGET_DIR/usr/data"
ln -sfn usr/data "$TARGET_DIR/data"

chmod 0755 "$TARGET_DIR"/etc/init.d/S21userdata "$TARGET_DIR"/etc/init.d/S90zees_recovery \
	"$TARGET_DIR"/etc/init.d/T90adb "$TARGET_DIR"/etc/init.d/adb/S440adb \
	"$TARGET_DIR"/sbin/usb_adb_enable.sh "$TARGET_DIR"/usr/bin/adb_reboot_prepare.sh \
	"$TARGET_DIR"/usr/bin/recovery_all.sh \
	"$TARGET_DIR"/usr/bin/usb_dev_mass_storage.sh

# exfatprogs is here for fsck.exfat alone; nothing here makes, relabels or
# images an exFAT volume.
rm -f "$TARGET_DIR"/usr/sbin/mkfs.exfat "$TARGET_DIR"/usr/sbin/tune.exfat \
	"$TARGET_DIR"/usr/sbin/exfatlabel "$TARGET_DIR"/usr/sbin/dump.exfat \
	"$TARGET_DIR"/usr/sbin/exfat2img

# zstd is here for libzstd alone (the app reads zstd system images); the
# command-line tools are not used.
rm -f "$TARGET_DIR"/usr/bin/zstd "$TARGET_DIR"/usr/bin/unzstd \
	"$TARGET_DIR"/usr/bin/zstdcat "$TARGET_DIR"/usr/bin/zstdmt \
	"$TARGET_DIR"/usr/bin/zstdgrep "$TARGET_DIR"/usr/bin/zstdless

# BusyBox's I2C applets are off (busybox.fragment), but Buildroot's target
# tree is incremental: links an earlier BusyBox installed stay unless removed.
rm -f "$TARGET_DIR"/usr/sbin/i2cget "$TARGET_DIR"/usr/sbin/i2cset \
	"$TARGET_DIR"/usr/sbin/i2cdump "$TARGET_DIR"/usr/sbin/i2cdetect \
	"$TARGET_DIR"/usr/sbin/i2ctransfer
