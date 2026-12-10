export ARCHS = arm64 arm64e
export TARGET = iphone:clang:latest:15.0
export THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = CarPlay SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CarZoom
CarZoom_FILES = Tweak.x
CarZoom_CFLAGS = -fobjc-arc
CarZoom_FRAMEWORKS = UIKit CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
