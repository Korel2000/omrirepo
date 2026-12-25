include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = NewSiriPrefs

NewSiriPrefs_FILES = NewSiriRootListController.m
NewSiriPrefs_INSTALL_PATH = /Library/PreferenceBundles
NewSiriPrefs_FRAMEWORKS = UIKit
NewSiriPrefs_PRIVATE_FRAMEWORKS = Preferences
NewSiriPrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/NewSiri.plist$(ECHO_END)
