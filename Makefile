APP := build/Nab.app
BUNDLE_ID := com.mafiefa.nab
SIGN_ID ?= -

# An ad-hoc signature is normally identified by its hash, which changes on every
# build and makes macOS forget the Screen Recording permission. Naming the
# requirement ourselves keeps it stable. A real certificate does not need this.
ifeq ($(SIGN_ID),-)
REQUIREMENT := --requirements '=designated => identifier "$(BUNDLE_ID)"'
endif

# Only a release has a version. It runs on every Mac, and its feed makes it update itself.
ifneq ($(VERSION)$(BUILD),)
ifeq ($(and $(VERSION),$(BUILD)),)
$(error A release needs both, for example: make app VERSION=1.0.1 BUILD=57)
endif
ARCHS := --arch arm64 --arch x86_64
FEED := https://github.com/mafiefa02/nab/releases/download/update-feed/appcast.xml
endif

PLIST := $(APP)/Contents/Info.plist

.PHONY: app install test clean

# actool hands its work to a background process that keeps the folder it was first
# started in, so it needs full paths. Otherwise the icon can end up in another checkout.
app:
	swift build -c release $(ARCHS)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources $(APP)/Contents/Frameworks
	products="$$(swift build -c release $(ARCHS) --show-bin-path)" && \
		cp "$$products/Nab" $(APP)/Contents/MacOS/Nab && \
		cp -R "$$products/Sparkle.framework" $(APP)/Contents/Frameworks/
	cp Info.plist $(PLIST)
ifdef FEED
	plutil -replace CFBundleShortVersionString -string "$(VERSION)" $(PLIST)
	plutil -replace CFBundleVersion -string "$(BUILD)" $(PLIST)
	plutil -insert SUFeedURL -string "$(FEED)" $(PLIST)
endif
	xcrun actool $(CURDIR)/Brand/Nab.icon --compile $(CURDIR)/$(APP)/Contents/Resources --app-icon Nab \
		--platform macosx --minimum-deployment-target 26.0 \
		--output-partial-info-plist $(CURDIR)/build/icon.plist --output-format human-readable-text
	codesign --force --sign "$(SIGN_ID)" $(REQUIREMENT) $(APP)

install: app
	rm -rf /Applications/Nab.app
	cp -R $(APP) /Applications/Nab.app

test:
	swift test

clean:
	rm -rf .build build
