TARGET := iphone:clang:16.5:14.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = XNoAds
XNoAds_FILES = Tweak.m ../noadscore/Core.m ../noadscore/Match.c ../noadscore/Guard.c
XNoAds_CFLAGS = -Wall -Wextra -DNA_NAME=\"XNoAds\" -DNA_VERSION=\"$(THEOS_PACKAGE_BASE_VERSION)\"
Tweak.m_CFLAGS = -fobjc-arc
../noadscore/Core.m_CFLAGS = -fobjc-arc
XNoAds_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
