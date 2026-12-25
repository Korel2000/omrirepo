include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AuraPrefs

AuraPrefs_FILES = AuraRootListController.m
AuraPrefs_INSTALL_PATH = /Library/PreferenceBundles
AuraPrefs_FRAMEWORKS = UIKit
AuraPrefs_PRIVATE_FRAMEWORKS = Preferences
AuraPrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/Aura.plist$(ECHO_END)
