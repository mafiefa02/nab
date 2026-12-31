APP := build/Cuplik.app
BUNDLE_ID := com.mafiefa.cuplik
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
	mkdir -p $(APP)/Contents/MacOS
	cp .build/release/Cuplik $(APP)/Contents/MacOS/Cuplik
	cp Info.plist $(APP)/Contents/Info.plist
	codesign --force --sign "$(SIGN_ID)" $(REQUIREMENT) $(APP)

install: app
	rm -rf /Applications/Cuplik.app
	cp -R $(APP) /Applications/Cuplik.app

test:
	swift test

clean:
	rm -rf .build build
