################################################################################
#
# aios-net
#
################################################################################

# Local sources. The project license is not decided yet; do not add one here.
AIOS_NET_VERSION = 0.5.1
AIOS_NET_SITE = $(BR2_EXTERNAL_AIOS_PATH)/package/aios-net
AIOS_NET_SITE_METHOD = local
AIOS_NET_LICENSE = LicenseRef-UNLICENSED
AIOS_NET_DEPENDENCIES = libopenssl

AIOS_REPO = $(abspath $(BR2_EXTERNAL_AIOS_PATH)/..)

define AIOS_NET_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -Wall -Wextra -std=c11 -O2 \
		-o $(@D)/aios-net \
		$(AIOS_REPO)/services/aios-net/aios-net.c \
		$(TARGET_LDFLAGS) -lssl -lcrypto
endef

define AIOS_NET_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/aios-net $(TARGET_DIR)/usr/bin/aios-net
	$(INSTALL) -D -m 0644 $(AIOS_REPO)/services/aios-net/net.conf \
		$(TARGET_DIR)/etc/aios/net.conf
endef

$(eval $(generic-package))
