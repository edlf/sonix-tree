# Sonix Tree

## Zee's Recovery

A replacement for HiBy's recovery app (`recoveryd`), run by the recovery
system (kernel2 + rootfs2). It installs `.upt` firmware from the microSD
card, backs up and restores partitions, does factory resets and can install
Zee's bootloader for USB fastboot. Source and details:
[recovery/README.md](recovery/README.md).

Build it for a player (R1 by default):

```
./build_recovery.sh
```

This writes `output/<model>/kernel2-recovery.xImage` (the kernel) and
`output/<model>/rootfs2-recovery.squashfs` (a Buildroot root fs of its own,
`buildroot/configs/sonix_recovery_defconfig`). Nothing comes from HiBy's
firmware. Flash both from the fastboot of Zee's bootloader (hold Volume down
at power-on):

```
./flash_recovery.sh            # r1; flashes kernel2 and rootfs2, then starts the recovery
```

## Sonix firmware

The kernel, the root fs (Buildroot, with Sonix Player built in) and
the `.upt` for both players, in one go:

```
./build_firmware.sh                  # output/<model>/<model>.upt
```

Or step by step:

```
./build_kernel.sh                    # the kernel and its module_driver/ (output/<model>/)
./build_rootfs.sh                    # the root fs and the player, with Buildroot (output/rootfs/)
./pack_firmware.sh                   # output/<model>/<model>.upt
./build_uboot.sh                     # U-Boot: output/<model>/u-boot-hiby_<model>.bin (with the
                                     # partition table), -cloner.bin (blank table), and both in .zip
```

The packer still takes from HiBy's own firmware what has no source (the
radios' and DACs' firmware blobs, the kernel modules, the Wi-Fi transfer
page); every script comes from this tree. Put it in `original_firmware/`
as `<model>(<version>).upt`. The first `build_rootfs.sh` builds the
toolchain and takes an hour or more.

Besides the `.upt` (install it from the card with the recovery),
`pack_firmware.sh` leaves the system's two images, taken back out of that
`.upt` so they always go together:
`output/<model>/kernel-system.xImage` and
`output/<model>/rootfs-system.squashfs`. To flash them with
fastboot instead:

```
./flash_system.sh              # r1; flashes kernel + rootfs, then reboots
./flash_system.sh --erase-ota  # the same, and erases the ota partition first
```

If the boot record says recovery (`ota:kernel2`, as after an update that did
not finish), the player starts the recovery after flashing; `--erase-ota`
makes the next boot the system (it also clears the boot logo choice). Both
scripts take `r3proii` too, and `--no-reboot` to stay in fastboot.

## A player without the recovery

Another U-Boot, for a partition table with no `kernel2` and `rootfs2`: their
29 MiB go to `rootfs` (45 to 74 MiB), and U-Boot itself installs the updates
the player asks for, `<model>.upt` from the top folder of the card. An
install cut short is offered again at the next start. There is no ADB, backup, card
repair or USB storage without the recovery.

```
./build_uboot.sh --no-recovery r1   # output/r1/u-boot-norecovery-hiby_r1.bin and, for the
                                    # 512 MiB Winbond flash, -hiby_r1-w25n04kv.bin
fastboot oem allow-table-update     # the next uboot image may change the partition table
fastboot flash uboot output/r1/u-boot-norecovery-hiby_r1.bin
```

The system and its settings stay; the recovery is gone once a larger system
is written over it. The way back is the same with `u-boot-hiby_<model>.bin`,
then the recovery and the system again. `fastboot flash rootfs` takes at most
48 MiB; a `.upt` may fill the partition. The normal image is not affected.

## A system on the microSD card

The bootloader's "Boot from microSD" starts a system from two partitions at
the end of the card, after the music's: a small FAT one with `xImage` (the
kernel) and `cmdline.txt` (its arguments, to edit at will), then the root fs,
the squashfs image written straight to its partition. Kernel and root fs are
the ones `pack_firmware.sh` makes for flash.

```
sudo ./make_sd_system.sh r1 /dev/sdX            # adds the partitions in the free space at the
                                                # end of the card, or updates the ones there
sudo ./make_sd_system.sh --format r1 /dev/sdX   # erases the card: music (exFAT) + system
```

Then hold Volume down at power-on and pick "Boot from microSD". It is
started by hand each time: any other start is the system in flash. Both use
the same `/usr/data`; if the card's system cannot mount it, it runs without
it and never erases it. The card has to stay in while it runs.

## Release zips

Per player, a zip with everything fastboot writes, and one each for the
system, the recovery and the bootloader, with the scripts that flash them
(Linux/macOS and Windows):

```
./package_release.sh           # output/release/, r1 and r3proii:
                               #   sonix-<model>-<version>.zip           everything
                               #   sonix-<model>-system-<version>.zip    kernel, rootfs
                               #   sonix-<model>-recovery-<version>.zip  kernel2, rootfs2
                               #   sonix-<model>-uboot-<version>.zip     both U-Boot images
```

The full zip holds `kernel-system.xImage`, `rootfs-system.squashfs`,
`kernel2-recovery.xImage`, `rootfs2-recovery.squashfs`,
`u-boot-hiby_<model>.bin`, `u-boot-hiby_<model>-cloner.bin`, `flash.sh`,
`flash.bat` and a `README.txt`; the others hold their part of it, with the
same scripts and README cut to it. Run `pack_firmware.sh`,
`build_recovery.sh` and `build_uboot.sh` first: a zip whose images are
missing is skipped, the others are still made. The full zip's flash scripts
flash the system and recovery, or `system`, `recovery` or `uboot` only; a
part's zip flashes that part. They check fastboot's `product` (`hiby_r1`,
`hiby_r3proii`) before writing, so a zip cannot go to the other player. The
`-cloner` image (blank partition table, for Ingenic's USB boot tool) is never
flashed by them.

`--legal-info` also writes `sonix-legal-info-<version>.zip`: Buildroot's
`legal-info` for both root fs (packages, versions, licence texts, no
sources), with the Linux and U-Boot licences. `--sources` adds that zip and:

```
./package_release.sh --legal-info  # + sonix-legal-info-<version>.zip
./package_release.sh --sources     # + that, sonix-sources-<version>/, sonix-hiby-files-<version>.zip
```

- `sonix-sources-<version>/`, a folder of source archives: sonix-tree and each submodule as
  `git archive`s (tracked files, uncommitted changes included), the
  Buildroot release, and every third-party source `legal-info` collects
  (target and host). Buildroot's own copies of the local packages are left
  out: they hold build output and the generated streaming-keys header.
- `sonix-hiby-files-<version>.zip`: the stock firmware's files the images
  carry (`STOCK_FILES` and `hbc3000.fw`), per player, taken from the
  packaged system root fs.

## Zee's Recovery on the player

On the player the app is `/usr/bin/zees_recovery`, its data is in
`/usr/share/zees-recovery/`, and it logs to `/tmp/zees_recovery.log`.
Volume up at power-on boots into it.
