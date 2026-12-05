################################################################################
#
# sonix-bt-uart-setup
#
################################################################################

SONIX_BT_UART_SETUP_VERSION = custom
SONIX_BT_UART_SETUP_SITE = $(BR2_EXTERNAL_SONIX_PATH)/../sonix-player/sonix-player/tools/system-programs/bt_uart_setup
SONIX_BT_UART_SETUP_SITE_METHOD = local
SONIX_BT_UART_SETUP_LICENSE = MIT
# The licence is the comment at the top of the source.
SONIX_BT_UART_SETUP_LICENSE_FILES = bt_uart_setup.c

define SONIX_BT_UART_SETUP_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -Wall -Wextra $(@D)/bt_uart_setup.c \
		-o $(@D)/bt_uart_setup $(TARGET_LDFLAGS)
endef

define SONIX_BT_UART_SETUP_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/bt_uart_setup $(TARGET_DIR)/usr/bin/bt_uart_setup
endef

$(eval $(generic-package))
