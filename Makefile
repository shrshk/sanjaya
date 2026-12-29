CONFIG ?= Debug
XCODEBUILD = xcodebuild -project Sanjaya.xcodeproj -configuration $(CONFIG) -quiet
HOST_APP = build/host/Build/Products/$(CONFIG)/Sanjaya Host.app

.PHONY: gen build build-host build-client install-host test codec-spike

gen:
	mkdir -p build
	xcodegen generate --quiet

# `make -j2 build` builds both apps at the same time. Each has its own build folder.
build: build-host build-client

build-host: gen
	$(XCODEBUILD) -scheme HostMac -derivedDataPath build/host -destination 'generic/platform=macOS' build

build-client: gen
	$(XCODEBUILD) -scheme ClientiOS -derivedDataPath build/client -destination 'generic/platform=iOS Simulator' build

# Outside the build folder, so the permissions belong to a copy that stays. Quit the old one first.
install-host: build-host
	mkdir -p "$(HOME)/Applications"
	ditto "$(HOST_APP)" "$(HOME)/Applications/Sanjaya Host.app"

test:
	swift test --package-path Packages/SanjayaKit

# H.264 against HEVC on drawn frames. Needs no permission. docs/DECISIONS.md has the run on the real screen.
codec-spike: build-host
	"$(HOST_APP)/Contents/MacOS/Sanjaya Host" --codec-spike drawn
