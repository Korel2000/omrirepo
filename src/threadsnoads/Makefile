TARGET := iphone:clang:16.5:14.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ThreadsNoAds
ThreadsNoAds_FILES = Tweak.m ../noadscore/Core.m ../noadscore/Match.c ../noadscore/Guard.c
ThreadsNoAds_CFLAGS = -Wall -Wextra -DNA_NAME=\"ThreadsNoAds\" -DNA_VERSION=\"$(THEOS_PACKAGE_BASE_VERSION)\"
Tweak.m_CFLAGS = -fobjc-arc
../noadscore/Core.m_CFLAGS = -fobjc-arc
ThreadsNoAds_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
