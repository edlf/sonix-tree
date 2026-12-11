################################################################################
#
# sonix-player
#
################################################################################

# The player's own checkout, the submodule beside this tree: what is there,
# committed or not, is what gets built. `make sonix-player-rebuild` (or
# ./build_rootfs.sh sonix-player-rebuild) takes the latest of it.
SONIX_PLAYER_VERSION = custom
SONIX_PLAYER_SITE = $(BR2_EXTERNAL_SONIX_PATH)/../sonix-player/sonix-player
SONIX_PLAYER_SITE_METHOD = local
SONIX_PLAYER_LICENSE = GPL-3.0
SONIX_PLAYER_LICENSE_FILES = LICENSE
SONIX_PLAYER_DEPENDENCIES = host-pkgconf alsa-lib freetype opusfile wavpack openssl fdk-aac libsndfile \
	zlib sqlite sonix-lvgl speexdsp
SONIX_PLAYER_INSTALL_IMAGES = YES

# Not copied into the build: what the checkout's host build leaves there,
# LVGL (sonix-lvgl's), and the key that seals the streaming keys, read from
# the checkout instead.
SONIX_PLAYER_OVERRIDE_SRCDIR_RSYNC_EXCLUSIONS = \
	--exclude /lvgl --exclude /tmp \
	--exclude /build_host --exclude /build_target --exclude /build_gen \
	--exclude /sonix_player --exclude /sonix_player_debug --exclude /sonix_player_host \
	--exclude /sonix_launch --exclude /sonix_logo --exclude /sonix_webcgi \
	--exclude /compile_commands.json \
	--exclude /streaming-keys.key

# The licence is the repository's, a level above what is copied.
define SONIX_PLAYER_COPY_LICENSE
	cp $(SONIX_PLAYER_SITE)/../LICENSE $(@D)/LICENSE
endef
SONIX_PLAYER_POST_RSYNC_HOOKS += SONIX_PLAYER_COPY_LICENSE

# LVGL where the sources look for it (#include "lvgl/lvgl.h", from -I.), and
# where the Makefile would otherwise clone it.
define SONIX_PLAYER_LINK_LVGL
	ln -sfn $(SONIX_LVGL_DIR) $(@D)/lvgl
endef
SONIX_PLAYER_POST_RSYNC_HOOKS += SONIX_PLAYER_LINK_LVGL

# WavPack 4.0 and earlier files too, as the player's own static build had it.
WAVPACK_CONF_OPTS += --enable-legacy

# TARGET_CPPFLAGS with the compilers: the Makefile sets its own CFLAGS, and
# what Buildroot defines for every program has to reach it too -- above all
# -D_TIME_BITS=64 (BR2_TIME_BITS_64). Built without it, the player has a
# 32-bit time_t: every stat() of a file dated past 2038 fails, SQLite cannot
# open a database in such a folder, and structs with a time_t in them
# (alsa-lib's timestamps) no longer match the libraries'.
SONIX_PLAYER_MAKE_OPTS = \
	CROSS_CC="$(TARGET_CC) $(TARGET_CPPFLAGS)" \
	CROSS_CXX="$(TARGET_CXX) $(TARGET_CPPFLAGS)" \
	CROSS_STRIP="$(TARGET_CROSS)strip" \
	PKG_CONFIG_TARGET="$(PKG_CONFIG_HOST_BINARY)" \
	STREAMKEYS_KEY="$(SONIX_PLAYER_SITE)/streaming-keys.key"

# The Wi-Fi transfer page only exists on a checkout that still has webcgi/
# (the minimal branch has none): with it, sonix_webcgi is built and the page
# installed; without it, neither, and whatever an earlier build left in the
# target is taken out.
SONIX_PLAYER_WEB = $(if $(wildcard $(SONIX_PLAYER_SITE)/webcgi),y)

define SONIX_PLAYER_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) $(SONIX_PLAYER_MAKE_OPTS) \
		sonix_player sonix_launch sonix_logo $(if $(SONIX_PLAYER_WEB),sonix_webcgi)
endef

# The Wi-Fi transfer page, served from /usr/share/web as it is (see "the
# document root" in src/system/net/wifitransfer.c): the page, sonix_webcgi
# linked in as its CGI programs (webcgi.h), the player's two faces as fonts/,
# and config.json, a link to what the player writes when it starts the
# server. hostname comes with the assets.
SONIX_PLAYER_WEB_CGI = list sonix-list upload download create move delete

define SONIX_PLAYER_INSTALL_WEB
	$(INSTALL) -D -m 0755 $(@D)/sonix_webcgi $(TARGET_DIR)/usr/bin/sonix_webcgi
	$(INSTALL) -D -m 0644 $(@D)/web/build/index.html $(TARGET_DIR)/usr/share/web/index.html
	for n in $(SONIX_PLAYER_WEB_CGI); do \
		ln -sfn /usr/bin/sonix_webcgi $(TARGET_DIR)/usr/share/web/$$n || exit 1; \
	done
	mkdir -p $(TARGET_DIR)/usr/share/web/fonts
	ln -sfn /usr/resource/sonix/fonts/default.otf $(TARGET_DIR)/usr/share/web/fonts/default.otf
	ln -sfn /usr/resource/sonix/fonts/bold.otf $(TARGET_DIR)/usr/share/web/fonts/bold.otf
	ln -sfn /tmp/sonix-web.json $(TARGET_DIR)/usr/share/web/config.json
endef

define SONIX_PLAYER_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/sonix_player $(TARGET_DIR)/usr/bin/sonix_player
	$(INSTALL) -D -m 0755 $(@D)/sonix_launch $(TARGET_DIR)/usr/bin/sonix_launch
	$(INSTALL) -D -m 0755 $(@D)/sonix_logo $(TARGET_DIR)/usr/bin/sonix_logo
	rm -rf $(TARGET_DIR)/usr/share/web
	rm -f $(TARGET_DIR)/usr/bin/sonix_webcgi
	$(if $(SONIX_PLAYER_WEB),$(SONIX_PLAYER_INSTALL_WEB))
endef

# The unstripped player, for addr2line and gdb on a crash log.
define SONIX_PLAYER_INSTALL_IMAGES_CMDS
	$(INSTALL) -D -m 0644 $(@D)/sonix_player_debug $(BINARIES_DIR)/sonix_player_debug
endef

$(eval $(generic-package))
