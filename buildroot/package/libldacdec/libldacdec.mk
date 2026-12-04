################################################################################
#
# libldacdec
#
################################################################################

# The latest commit (2025-02-20); the project has no tags.
LIBLDACDEC_VERSION = c90094b15e25aef0e47c6d775fa94aceb36cabbc
LIBLDACDEC_SITE = https://github.com/anonymix007/libldacdec.git
LIBLDACDEC_SITE_METHOD = git
# AOSP's libldac, for its headers and tables.
LIBLDACDEC_GIT_SUBMODULES = YES
# The repository has no LICENSE file and no notice in its README or sources
# (checked at this commit). The submodule is AOSP's, Apache-2.0.
LIBLDACDEC_LICENSE = unknown (none stated), Apache-2.0 (libldac)
LIBLDACDEC_LICENSE_FILES = libldac/NOTICE
LIBLDACDEC_INSTALL_STAGING = YES

# Only the library: the Makefile's own CFLAGS have -march=native and its
# sample programs want libsndfile. Its target rule adds -shared and the
# soname; the CFLAGS given here replace its own, so -fpic and the include
# paths are repeated.
LIBLDACDEC_MAKE_OPTS = \
	CC="$(TARGET_CC)" \
	CFLAGS="$(TARGET_CFLAGS) -fpic -std=gnu11 -Ilibldac/inc -Ilibldac/src -DDOUBLE64 -DVERSION=\\\"$(LIBLDACDEC_VERSION)\\\""

define LIBLDACDEC_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) $(LIBLDACDEC_MAKE_OPTS) libldacdec.so
endef

# bluez-alsa links it as libldacdec.so (no version), and the soname is
# libldacdec.so.1: both names, as the stock firmware had them.
define LIBLDACDEC_INSTALL_LIB
	$(INSTALL) -D -m 0755 $(@D)/libldacdec.so $(1)/usr/lib/libldacdec.so.1
	ln -sf libldacdec.so.1 $(1)/usr/lib/libldacdec.so
endef

define LIBLDACDEC_INSTALL_STAGING_CMDS
	$(call LIBLDACDEC_INSTALL_LIB,$(STAGING_DIR))
	$(INSTALL) -D -m 0644 $(@D)/libldacBT_dec.h $(STAGING_DIR)/usr/include/ldac/libldacBT_dec.h
	$(INSTALL) -D -m 0644 $(LIBLDACDEC_PKGDIR)/ldacBT-dec.pc $(STAGING_DIR)/usr/lib/pkgconfig/ldacBT-dec.pc
endef

define LIBLDACDEC_INSTALL_TARGET_CMDS
	$(call LIBLDACDEC_INSTALL_LIB,$(TARGET_DIR))
endef

$(eval $(generic-package))
