# Standalone scrollshot CC bundle (SpringBoard capture) + Preferences pane.
export THEOS_PACKAGE_DIR = build
ARCHS = arm64 arm64e
TARGET := iphone:clang:16.5:15.0

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PicsewCC
PicsewCC_BUNDLE_EXTENSION = bundle
PicsewCC_FILES = PicsewCC.m SSScrollStitcher.mm SSFrameRenderer.m PCWConfig.m
PicsewCC_RESOURCE_DIRS = Resources
PicsewCC_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
PicsewCC_FRAMEWORKS = UIKit CoreGraphics QuartzCore Photos AudioToolbox AVFoundation
PicsewCC_INSTALL_PATH = /Library/ControlCenter/Bundles
PicsewCC_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup -lm
include $(THEOS_MAKE_PATH)/bundle.mk

TWEAK_NAME = PCWPrefs
PCWPrefs_FILES = PCWPrefs.m PCWConfig.m
PCWPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
PCWPrefs_FRAMEWORKS = UIKit
PCWPrefs_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup
PCWPrefs_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries
include $(THEOS_MAKE_PATH)/tweak.mk