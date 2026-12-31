TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MoVoice
MoVoice_FILES = Tweak.xm MVSpeech.m
MoVoice_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-error=arc-retain-cycles -Wno-error=deprecated-declarations
MoVoice_FRAMEWORKS = UIKit AVFoundation CoreMedia
MoVoice_PRIVATE_FRAMEWORKS =

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 MomoChat momo Momo 2>/dev/null; killall -9 Soul 2>/dev/null; killall -9 小红书 2>/dev/null; true"
