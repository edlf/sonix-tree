################################################################################
#
# sonix-dmrd
#
################################################################################

# v0.3.1, by commit.
SONIX_DMRD_VERSION = 3d87b3678bef4d0886cc526fe75d5e1285704310
SONIX_DMRD_SITE = https://github.com/hzeller/gmrender-resurrect
SONIX_DMRD_SITE_METHOD = git
SONIX_DMRD_LICENSE = GPL-2.0+
SONIX_DMRD_LICENSE_FILES = COPYING
SONIX_DMRD_DEPENDENCIES = libupnp host-pkgconf

# The player's output for it, the GLib shim and the patch that wires them in.
SONIX_DMRD_SONIX = $(BR2_EXTERNAL_SONIX_PATH)/../sonix-player/sonix-player/tools/system-programs/gmrender

define SONIX_DMRD_APPLY_SONIX
	$(APPLY_PATCHES) $(@D) $(SONIX_DMRD_SONIX) sonix-output.patch
	cp $(SONIX_DMRD_SONIX)/glib.h $(SONIX_DMRD_SONIX)/glib.c \
		$(SONIX_DMRD_SONIX)/output_sonix.c $(SONIX_DMRD_SONIX)/output_sonix.h $(@D)/src/
endef
SONIX_DMRD_POST_PATCH_HOOKS += SONIX_DMRD_APPLY_SONIX

# What configure would have written; its configure wants GLib and GStreamer,
# neither of which this build uses.
define SONIX_DMRD_CONFIG_H
// written by sonix-dmrd.mk, in place of configure's
#define HAVE_LIBUPNP 1
#define HAVE_SONIX 1
#define SONIX_READY_FILE "/data/dlna_result.txt"
#define PACKAGE_NAME "gmediarender"
#define PACKAGE_STRING "gmediarender 0.3.1-sonix"
#define PACKAGE_VERSION "0.3.1-sonix"
endef
export SONIX_DMRD_CONFIG_H

SONIX_DMRD_SRCS = main.c upnp_service.c upnp_control.c upnp_connmgr.c \
	upnp_transport.c song-meta-data.c variable-container.c upnp_device.c \
	upnp_renderer.c webserver.c output.c logging.c xmldoc.c xmlescape.c \
	glib.c output_sonix.c

define SONIX_DMRD_BUILD_CMDS
	echo "$$SONIX_DMRD_CONFIG_H" > $(@D)/src/config.h
	echo '#define GM_COMPILE_VERSION "0.3.1-sonix"' > $(@D)/src/git-version.h
	cd $(@D)/src && $(TARGET_CC) $(TARGET_CFLAGS) -std=gnu99 -Wall -DHAVE_CONFIG_H -I. \
		`$(PKG_CONFIG_HOST_BINARY) --cflags libupnp` \
		-DPKG_DATADIR='"/usr/share/gmediarender"' \
		$(SONIX_DMRD_SRCS) -o dmrd $(TARGET_LDFLAGS) \
		`$(PKG_CONFIG_HOST_BINARY) --libs libupnp` -lpthread -lm
endef

define SONIX_DMRD_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/src/dmrd $(TARGET_DIR)/usr/bin/dmrd
endef

$(eval $(generic-package))
