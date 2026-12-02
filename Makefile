THEOS_PACKAGE_SCHEME = rootless
ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
INSTALL_TARGET_PROCESSES = SpringBoard Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ForegroundVPN
ForegroundVPN_FILES = Tweak.m
ForegroundVPN_CFLAGS = -fobjc-arc -fno-ptrauth-objc-class-ro
ForegroundVPN_FRAMEWORKS = Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += Prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
