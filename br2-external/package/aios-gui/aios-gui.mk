################################################################################
#
# aios-gui
#
################################################################################

# Local sources. The project license is not decided yet; do not add one here.
AIOS_GUI_VERSION = 0.6.0
AIOS_GUI_SITE = $(BR2_EXTERNAL_AIOS_PATH)/package/aios-gui
AIOS_GUI_SITE_METHOD = local
AIOS_GUI_LICENSE = LicenseRef-UNLICENSED

AIOS_REPO = $(abspath $(BR2_EXTERNAL_AIOS_PATH)/..)

define AIOS_GUI_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -Wall -Wextra -std=c11 -O2 \
		-o $(@D)/aios-gui \
		$(AIOS_REPO)/services/aios-gui/aios-gui.c
endef

define AIOS_GUI_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/aios-gui $(TARGET_DIR)/usr/bin/aios-gui
endef

$(eval $(generic-package))
