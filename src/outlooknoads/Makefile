TARGET := iphone:clang:16.5:14.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = OutlookNoAds
OutlookNoAds_FILES = Tweak.m Match.c Guard.c
OutlookNoAds_CFLAGS = -Wall -Wextra
Tweak.m_CFLAGS = -fobjc-arc
OutlookNoAds_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
