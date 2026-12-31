APP := build/Nab.app
BUNDLE_ID := com.mafiefa.nab
SIGN_ID ?= -

# An ad-hoc signature is normally identified by its hash, which changes on every
# build and makes macOS forget the Screen Recording permission. Naming the
# requirement ourselves keeps it stable. A real certificate does not need this.
ifeq ($(SIGN_ID),-)
REQUIREMENT := --requirements '=designated => identifier "$(BUNDLE_ID)"'
endif

.PHONY: app install test clean

app:
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp .build/release/Nab $(APP)/Contents/MacOS/Nab
	cp Info.plist $(APP)/Contents/Info.plist
	xcrun actool Brand/Nab.icon --compile $(APP)/Contents/Resources --app-icon Nab \
		--platform macosx --minimum-deployment-target 26.0 \
		--output-partial-info-plist build/icon.plist --output-format human-readable-text
	codesign --force --sign "$(SIGN_ID)" $(REQUIREMENT) $(APP)

install: app
	rm -rf /Applications/Nab.app
	cp -R $(APP) /Applications/Nab.app

test:
	swift test

clean:
	rm -rf .build build
