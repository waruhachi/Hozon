BUNDLE_NAME = HozonPreferences

# Absolute, so arm64 and arm64e don't share the shared file's objects.
$(BUNDLE_NAME)_FILES = $(wildcard Controllers/*.m) $(wildcard Helpers/*.m) $(abspath ../Shared/HozonLocalization/HozonLocalization.m)
$(BUNDLE_NAME)_CFLAGS = -fobjc-arc
$(BUNDLE_NAME)_FRAMEWORKS = UIKit
$(BUNDLE_NAME)_PRIVATE_FRAMEWORKS = Preferences
$(BUNDLE_NAME)_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/bundle.mk
