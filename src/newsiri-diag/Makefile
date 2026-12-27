TARGET := iphone:clang:16.5:14.0
ARCHS = arm64 arm64e
export THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard SiriViewService SiriNCService assistantd

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NewSiriDiag
NewSiriDiag_FILES = Tweak.x
NewSiriDiag_CFLAGS = -fobjc-arc -Wall
NewSiriDiag_FRAMEWORKS = Foundation UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
