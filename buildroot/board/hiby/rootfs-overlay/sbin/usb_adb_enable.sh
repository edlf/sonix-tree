#!/bin/sh
# Run by adbd once its FunctionFS descriptors are written (see
# board/hiby/patches/android-tools): binds the adb gadget to the USB
# controller.
ls /sys/class/udc/ >/sys/kernel/config/usb_gadget/adb_demo/UDC
