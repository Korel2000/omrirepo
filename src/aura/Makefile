TARGET := iphone:clang:16.5:14.0
ARCHS = arm64 arm64e
export THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = assistantd SiriViewService

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Aura
Aura_FILES = Tweak.x AURManager.m AUROverlayWindow.m AURStreamClient.m AURBridge.m
Aura_CFLAGS = -fobjc-arc -Wall
Aura_FRAMEWORKS = UIKit Foundation AVFoundation

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += auraprefs
include $(THEOS_MAKE_PATH)/aggregate.mk
