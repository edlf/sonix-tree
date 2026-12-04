################################################################################
#
# sonix-shairport
#
################################################################################

SONIX_SHAIRPORT_VERSION = d65b8e86e3048181d7c002bada4d879ee49f3f84
SONIX_SHAIRPORT_SITE = https://github.com/abrasive/shairport
SONIX_SHAIRPORT_SITE_METHOD = git
SONIX_SHAIRPORT_LICENSE = MIT, BSD-3-Clause (alac, getopt_long, tinysvcmdns)
SONIX_SHAIRPORT_LICENSE_FILES = LICENSES
SONIX_SHAIRPORT_DEPENDENCIES = openssl

# The player's output for it, and the patch that adds it: in the player's
# tree, beside the build for the stock root fs (tools/system-libs/build.sh).
SONIX_SHAIRPORT_OT = $(BR2_EXTERNAL_SONIX_PATH)/../sonix-player/sonix-player/tools/system-libs/shairport

define SONIX_SHAIRPORT_APPLY_OT
	$(APPLY_PATCHES) $(@D) $(SONIX_SHAIRPORT_OT) sonix-ot.patch
	cp $(SONIX_SHAIRPORT_OT)/audio_ot.c $(SONIX_SHAIRPORT_OT)/ot.h $(@D)/
endef
SONIX_SHAIRPORT_POST_PATCH_HOOKS += SONIX_SHAIRPORT_APPLY_OT

# Its own configure only picks audio backends; build.sh's single compiler
# line is the build, the same sources and options, against OpenSSL 3. The
# RSA and AES calls it makes are deprecated there, not gone.
SONIX_SHAIRPORT_SRCS = shairport.c daemon.c rtsp.c mdns.c mdns_external.c \
	mdns_tinysvcmdns.c common.c rtp.c metadata.c player.c alac.c audio.c \
	audio_dummy.c audio_pipe.c tinysvcmdns.c audio_ot.c

define SONIX_SHAIRPORT_BUILD_CMDS
	printf '// written by sonix-shairport.mk\n#define CONFIG_HAVE_GETOPT_H\n#define CONFIG_SONIX\n' > $(@D)/config.h
	echo '"1.0-sonix"' > $(@D)/version.h
	cd $(@D) && $(TARGET_CC) $(TARGET_CFLAGS) -Wall -Wno-deprecated-declarations \
		-include config.h -I. $(SONIX_SHAIRPORT_SRCS) -o shairport \
		$(TARGET_LDFLAGS) -lcrypto -lm -lpthread
endef

define SONIX_SHAIRPORT_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/shairport $(TARGET_DIR)/usr/bin/shairport
endef

$(eval $(generic-package))
