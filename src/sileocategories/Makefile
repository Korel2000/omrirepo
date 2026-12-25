TARGET := iphone:clang:16.5:14.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SileoCategories
SileoCategories_FILES = Tweak.m
SileoCategories_CFLAGS = -fobjc-arc -Wall -Wextra

include $(THEOS_MAKE_PATH)/tweak.mk
