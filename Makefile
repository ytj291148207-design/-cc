# Self-contained CC module + app-process ReplayKit capture agent + Preferences pane.
export THEOS_PACKAGE_DIR = build
ARCHS = arm64 arm64e
TARGET := iphone:clang:16.5:15.0

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PicsewCC
PicsewCC_BUNDLE_EXTENSION = bundle
PicsewCC_FILES = PicsewCC.m
PicsewCC_RESOURCE_DIRS = Resources
PicsewCC_CFLAGS = -fobjc-arc
PicsewCC_FRAMEWORKS = UIKit CoreGraphics QuartzCore
PicsewCC_INSTALL_PATH = /Library/ControlCenter/Bundles
PicsewCC_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup
include $(THEOS_MAKE_PATH)/bundle.mk

TWEAK_NAME = PCWCaptureAgent PCWPrefs
PCWCaptureAgent_FILES = PCWCaptureAgent.m YJScrollShotKit.m YJScrollShot.c
PCWCaptureAgent_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
PCWCaptureAgent_FRAMEWORKS = UIKit CoreGraphics AVFoundation ReplayKit Photos CoreImage
PCWCaptureAgent_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup -lm
PCWCaptureAgent_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries
PCWPrefs_FILES = PCWPrefs.m
PCWPrefs_CFLAGS = -fobjc-arc
PCWPrefs_FRAMEWORKS = UIKit
PCWPrefs_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup
PCWPrefs_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries
include $(THEOS_MAKE_PATH)/tweak.mk
