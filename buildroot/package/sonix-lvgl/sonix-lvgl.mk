################################################################################
#
# sonix-lvgl
#
################################################################################

# The version the player's Makefile asks for (LVGL_VER there): it refuses any
# other.
SONIX_LVGL_VERSION = 9.6.0
SONIX_LVGL_SITE = $(call github,lvgl,lvgl,v$(SONIX_LVGL_VERSION))
SONIX_LVGL_LICENSE = MIT
SONIX_LVGL_LICENSE_FILES = LICENCE.txt

# Sources only: sonix-player compiles them with its lv_conf.h.
SONIX_LVGL_INSTALL_TARGET = NO

$(eval $(generic-package))
