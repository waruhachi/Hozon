TWEAK_NAME = Hozon

# Absolute, so arm64 and arm64e don't share the shared file's objects.
$(TWEAK_NAME)_FILES = $(TWEAK_NAME).x $(wildcard HozonMedia/*.m) $(wildcard HozonDownloads/*.m) $(wildcard HozonProcessing/*.m) $(wildcard HozonInterface/*.m) $(abspath ../Shared/HozonLocalization/HozonLocalization.m)
$(TWEAK_NAME)_CFLAGS = -fobjc-arc
$(TWEAK_NAME)_FRAMEWORKS = UIKit WebKit AVFoundation AVKit CoreMedia AudioToolbox ImageIO CoreGraphics

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk
