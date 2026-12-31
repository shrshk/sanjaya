CONFIG ?= Debug
XCODEBUILD = xcodebuild -project Sanjaya.xcodeproj -configuration $(CONFIG) -quiet
HOST_APP = build/host/Build/Products/$(CONFIG)/Sanjaya Host.app

.PHONY: gen build build-host build-client install-host setup test codec-spike

# The two folders are for optional languages. Xcode wants them to be there, and empty is fine.
gen:
	mkdir -p build/translate/Translate build/voice/VoicePacks
	xcodegen generate --quiet

# `make -j2 build` builds both apps at the same time. Each has its own build folder.
build: build-host build-client

build-host: gen
	$(XCODEBUILD) -scheme HostMac -derivedDataPath build/host -destination 'generic/platform=macOS' build

build-client: gen
	$(XCODEBUILD) -scheme ClientiOS -derivedDataPath build/client -destination 'generic/platform=iOS Simulator' build

# Outside the build folder, so the permissions belong to a copy that stays. Quit the old one first.
# Files left from an older version would break the signature, so the copy is exact.
install-host: build-host
	mkdir -p "$(HOME)/Applications"
	rsync -a --delete "$(HOST_APP)/" "$(HOME)/Applications/Sanjaya Host.app/"

# For someone who only wants to use it: builds the Mac app without the debug tools, installs it and opens its setup.
setup:
	$(MAKE) install-host CONFIG=Release
	open "$(HOME)/Applications/Sanjaya Host.app"

test:
	swift test --package-path Packages/SanjayaKit

# H.264 against HEVC on drawn frames. Needs no permission. docs/DECISIONS.md has the run on the real screen.
codec-spike: build-host
	"$(HOST_APP)/Contents/MacOS/Sanjaya Host" --codec-spike drawn
