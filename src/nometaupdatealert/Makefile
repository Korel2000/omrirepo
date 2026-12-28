TARGET := iphone:clang:16.5:14.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME ?= rootless
INSTALL_TARGET_PROCESSES = Facebook Instagram Barcelona Messenger

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NoMetaUpdateAlert
NoMetaUpdateAlert_FILES = Tweak.x Match.c
NoMetaUpdateAlert_CFLAGS = -Wall -Wextra
Tweak.x_CFLAGS = -fobjc-arc
NoMetaUpdateAlert_FRAMEWORKS = UIKit CoreText StoreKit

include $(THEOS_MAKE_PATH)/tweak.mk
