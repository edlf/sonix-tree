################################################################################
#
# zees-recovery
#
################################################################################

# The recovery's own checkout, the submodule beside this tree: what is there,
# committed or not, is what gets built (./build_recovery.sh rebuilds it).
ZEES_RECOVERY_VERSION = custom
ZEES_RECOVERY_SITE = $(BR2_EXTERNAL_SONIX_PATH)/../recovery
ZEES_RECOVERY_SITE_METHOD = local
ZEES_RECOVERY_LICENSE = GPL-2.0
ZEES_RECOVERY_LICENSE_FILES = LICENSE.md
ZEES_RECOVERY_DEPENDENCIES = host-pkgconf freetype sonix-lvgl zstd
ZEES_RECOVERY_INSTALL_IMAGES = YES

# What the checkout's own (simulator) builds leave there.
ZEES_RECOVERY_OVERRIDE_SRCDIR_RSYNC_EXCLUSIONS = \
	--exclude /build --exclude /deps --exclude /sim --exclude /lvgl

# LVGL where the sources look for it (#include "lvgl/lvgl.h", from -I.):
# a link at the top. Not in deps/: -Ideps/lvgl/.. would resolve through the
# link, to the folder above sonix-lvgl's.
define ZEES_RECOVERY_LINK_LVGL
	ln -sfn $(SONIX_LVGL_DIR) $(@D)/lvgl
endef
ZEES_RECOVERY_POST_RSYNC_HOOKS += ZEES_RECOVERY_LINK_LVGL

# The copy has no .git: the version is the checkout's.
ZEES_RECOVERY_GIT_VERSION = \
	$(shell git -C $(ZEES_RECOVERY_SITE) describe --always --dirty 2>/dev/null || echo unknown)

ZEES_RECOVERY_MODELS = r1 r3proii

# TARGET_CPPFLAGS with the compiler, since the Makefile sets its own CFLAGS:
# -D_TIME_BITS=64 (BR2_TIME_BITS_64) above all, or the app's time_t stays
# 32-bit and files dated past 2038 cannot be stat()ed.
ZEES_RECOVERY_MAKE_OPTS = \
	CROSS_CC="$(TARGET_CC) $(TARGET_CPPFLAGS)" \
	CROSS_STRIP="$(TARGET_CROSS)strip" \
	PKG_CONFIG_TARGET="$(PKG_CONFIG_HOST_BINARY)" \
	LVGL_DIR=$(@D)/lvgl \
	VERSION="$(ZEES_RECOVERY_GIT_VERSION)"

define ZEES_RECOVERY_BUILD_CMDS
	$(foreach m,$(ZEES_RECOVERY_MODELS),
		$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) $(ZEES_RECOVERY_MAKE_OPTS) MODEL=$(m) all
	)
endef

define ZEES_RECOVERY_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0644 $(@D)/assets/fonts/default.otf \
		$(TARGET_DIR)/usr/share/zees-recovery/default.otf
endef

# One per player, and unstripped for addr2line and gdb.
define ZEES_RECOVERY_INSTALL_IMAGES_CMDS
	$(foreach m,$(ZEES_RECOVERY_MODELS),
		$(INSTALL) -D -m 0755 $(@D)/build/$(m)/zees_recovery \
			$(BINARIES_DIR)/zees_recovery-$(m)
		$(INSTALL) -D -m 0644 $(@D)/build/$(m)/zees_recovery.debug \
			$(BINARIES_DIR)/zees_recovery-$(m).debug
	)
endef

$(eval $(generic-package))
