################################################################################
#
# libldac
#
################################################################################

# v2.0.2.6, the latest tag. By commit: that name is also a branch.
LIBLDAC_VERSION = 6579bd585a618f2e1612b3c1650d2b7fcfb1d43f
LIBLDAC_SITE = https://github.com/EHfive/ldacBT.git
LIBLDAC_SITE_METHOD = git
# The encoder itself: AOSP's platform/external/libldac.
LIBLDAC_GIT_SUBMODULES = YES
LIBLDAC_LICENSE = Apache-2.0
LIBLDAC_LICENSE_FILES = LICENSE libldac/NOTICE
LIBLDAC_INSTALL_STAGING = YES
# The X1600 has an FPU.
LIBLDAC_CONF_OPTS = -DLDAC_SOFT_FLOAT=OFF -DINSTALL_LIBDIR=/usr/lib

$(eval $(cmake-package))
