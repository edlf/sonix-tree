# Sonix Tree

## Zee's Recovery

A replacement for HiBy's recovery app (`recoveryd`), run by the recovery
system (kernel2 + rootfs2). It installs `.upt` firmware from the microSD
card, backs up and restores partitions, does factory resets and can install
Zee's bootloader for USB fastboot. Source and details:
[recovery/README.md](recovery/README.md).

Build it for a player (R1 by default):

```
./build_recovery.sh --stock-kernel
```

This writes `output/<model>/rootfs2-recovery.squashfs`, for HiBy's own
kernel2. Without `--stock-kernel` the recovery runs the 4.4 Sonix kernel
and also writes `output/<model>/kernel2-recovery.xImage`, but that kernel's
source is no longer in this tree: it only works with an `xImage`,
`modules/` and `modules.builtin` left in `output/<model>/` by an earlier
build. Flash the result from the fastboot of Zee's bootloader (hold
Play/Pause at power-on):

```
./flash_recovery.sh            # r1; flashes rootfs2 (and kernel2 if built), then starts the recovery
```

## Sonix firmware

The 6.6 kernel, the root fs (Buildroot, with Sonix Player built in) and
the `.upt` for both players, in one go:

```
./build_firmware.sh                  # output/<model>/kernel-6.6/<model>.upt
```

Or step by step:

```
./build_kernel.sh                    # the 6.6 kernel and its module_driver/ (output/<model>/kernel-6.6/)
./build_rootfs.sh                    # the root fs and the player, with Buildroot (output/rootfs/)
./pack_firmware.sh                   # output/<model>/kernel-6.6/<model>.upt
./build_uboot.sh                     # U-Boot (output/<model>/u-boot-hiby_<model>.zip)
```

The packer still starts from HiBy's own firmware for the files that are
the device's (firmware blobs, init scripts): put it in `original_firmware/`
as `<model>(<version>).upt`. The first `build_rootfs.sh` builds the
toolchain and takes an hour or more.

Besides the `.upt` (install it from the card with the recovery),
`pack_firmware.sh` leaves the system's two images, taken back out of that
`.upt` so they always go together:
`output/<model>/kernel-6.6/kernel-system.xImage` and
`output/<model>/kernel-6.6/rootfs-system.squashfs`. To flash them with
fastboot instead:

```
./flash_system.sh              # r1; flashes kernel + rootfs, then reboots
./flash_system.sh --erase-ota  # the same, and erases the ota partition first
```

If the boot record says recovery (`ota:kernel2`, as after an update that did
not finish), the player starts the recovery after flashing; `--erase-ota`
makes the next boot the system (it also clears the boot logo choice). Both
scripts take `r3proii` too, and `--no-reboot` to stay in fastboot.

On the player the app is `/usr/bin/zees_recovery`, its data is in
`/usr/share/zees-recovery/`, and it logs to `/tmp/zees_recovery.log`.
Volume up at power-on boots into it.
