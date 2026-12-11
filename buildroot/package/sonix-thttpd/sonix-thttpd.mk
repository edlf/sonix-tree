################################################################################
#
# sonix-thttpd
#
################################################################################

SONIX_THTTPD_VERSION = 2.29
SONIX_THTTPD_SITE = https://acme.com/software/thttpd
SONIX_THTTPD_SOURCE = thttpd-$(SONIX_THTTPD_VERSION).tar.gz
SONIX_THTTPD_LICENSE = BSD-2-Clause
# The licence is the comment at the top of each source file.
SONIX_THTTPD_LICENSE_FILES = thttpd.c
SONIX_THTTPD_DEPENDENCIES = $(if $(BR2_PACKAGE_LIBXCRYPT),libxcrypt)

# Its configure cannot run the mmap test when cross-compiling, and without
# mmap every file is read() into memory whole. Large files: the transfer page
# serves music files of any size.
#
# And no sigset(): glibc still has it but no longer declares it. Without it
# thttpd uses signal(), which on glibc has the same (BSD) semantics.
SONIX_THTTPD_CONF_ENV = ac_cv_func_mmap_fixed_mapped=yes ac_cv_func_sigset=no

# Its configure tests and sources are old C (implicit int, implicit
# declarations, () prototypes): errors since GCC 14, and C23 by default
# since GCC 15. -fpermissive makes them warnings again.
SONIX_THTTPD_CFLAGS = $(TARGET_CFLAGS) -std=gnu17 -fpermissive
SONIX_THTTPD_CONF_ENV += CFLAGS="$(SONIX_THTTPD_CFLAGS)"

define SONIX_THTTPD_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D) thttpd \
		CCOPT="$(SONIX_THTTPD_CFLAGS) -D_LARGEFILE_SOURCE -D_LARGEFILE64_SOURCE -D_FILE_OFFSET_BITS=64"
endef

# Only the server: the CGI samples, htpasswd and makeweb are not wanted.
define SONIX_THTTPD_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/thttpd $(TARGET_DIR)/usr/bin/thttpd
endef

$(eval $(autotools-package))
