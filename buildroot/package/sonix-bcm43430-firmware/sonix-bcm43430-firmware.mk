################################################################################
#
# sonix-bcm43430-firmware
#
################################################################################

# The same tarball as Buildroot's linux-firmware package, from the same
# download folder: one download, and the version moves with Buildroot's.
SONIX_BCM43430_FIRMWARE_VERSION = $(LINUX_FIRMWARE_VERSION)
SONIX_BCM43430_FIRMWARE_SOURCE = $(LINUX_FIRMWARE_SOURCE)
SONIX_BCM43430_FIRMWARE_SITE = $(LINUX_FIRMWARE_SITE)
SONIX_BCM43430_FIRMWARE_DL_SUBDIR = linux-firmware
SONIX_BCM43430_FIRMWARE_LICENSE = Cypress (LICENCE.cypress)
SONIX_BCM43430_FIRMWARE_LICENSE_FILES = LICENSES/LICENCE.cypress
SONIX_BCM43430_FIRMWARE_REDISTRIBUTE = YES

SONIX_BCM43430_FIRMWARE_FILES = \
	cypress/cyfmac43430-sdio.bin \
	cypress/cyfmac43430-sdio.clm_blob

# Only what is installed comes out of the tarball, which is hundreds of MB
# unpacked.
define SONIX_BCM43430_FIRMWARE_EXTRACT_CMDS
	$(XZCAT) $(SONIX_BCM43430_FIRMWARE_DL_DIR)/$(SONIX_BCM43430_FIRMWARE_SOURCE) | \
		$(TAR) --strip-components=1 -C $(@D) $(TAR_OPTIONS) - \
		--wildcards $(addprefix '*/',$(SONIX_BCM43430_FIRMWARE_FILES)) '*/LICENCE.cypress'
endef

define SONIX_BCM43430_FIRMWARE_INSTALL_TARGET_CMDS
	$(foreach f,$(SONIX_BCM43430_FIRMWARE_FILES),
		$(INSTALL) -D -m 0644 $(@D)/$(f) $(TARGET_DIR)/lib/firmware/$(f)
	)
endef

$(eval $(generic-package))
