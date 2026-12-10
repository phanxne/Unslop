SDK      := $(shell xcrun --sdk iphoneos --show-sdk-path)
OUT      := build/Unslop.dylib
MIN_IOS  := 16.4

all: $(OUT)

SRC := $(wildcard Sources/*.m)
SWIFT_SRC := $(wildcard Sources/*.swift)
SWIFT_LIB := $(dir $(shell xcrun -f swiftc))../lib/swift

# SwiftUI screens: one object file, calling into the Objective-C side through Unslop.h.
# $(1) = target triple, $(2) = SDK path, $(3) = output object
swift_obj = xcrun swiftc -target $(1) -sdk $(2) -module-name UnslopUI -parse-as-library -wmo -O \
	  -import-objc-header Sources/Unslop.h -c -o $(3) $(SWIFT_SRC)
# $(1) = SDK path, $(2) = platform folder of the Swift libraries
swift_link = -L$(1)/usr/lib/swift -L$(SWIFT_LIB)/$(2) -Xlinker -rpath -Xlinker /usr/lib/swift -framework SwiftUI

build/swift.o: $(SWIFT_SRC) Sources/Unslop.h
	@mkdir -p build
	$(call swift_obj,arm64-apple-ios$(MIN_IOS),$(SDK),$@)

$(OUT): $(SRC) Sources/Unslop.h build/swift.o
	@mkdir -p build
	xcrun -sdk iphoneos clang -arch arm64 -dynamiclib -fobjc-arc -Wall \
	  -miphoneos-version-min=$(MIN_IOS) -isysroot $(SDK) \
	  -framework Foundation -framework UIKit -framework CoreGraphics -framework UniformTypeIdentifiers -framework QuickLook -framework PhotosUI -framework CoreData -lsqlite3 \
	  $(call swift_link,$(SDK),iphoneos) \
	  -install_name @rpath/Unslop.dylib -o $@ $(SRC) build/swift.o
	@command -v ldid >/dev/null && ldid -S $@ || true

# make ipa IPA=path/to/decrypted.ipa
ipa: $(OUT)
	@test -n "$(IPA)" || (echo "usage: make ipa IPA=<decrypted.ipa>"; exit 1)
	python3 scripts/inject.py "$(IPA)" $(OUT) build/Viber-Unslop.ipa

# Device re-sign + install, always with the same signing identity so the
# keychain-access-group never drifts between builds (a drift signs you out of
# Viber, since the login token becomes unreachable under the new group).
# Set these once in your shell profile, not in the repo:
#   export PROFILE=/path/to/profile.mobileprovision
#   export IDENTITY="Apple Development: Your Name (TEAMID)"
#   export DEVICE=<udid>
GROUP_TAG ?= unslop.vbr1

install: ipa
	@test -n "$(PROFILE)" || (echo "usage: PROFILE=<.mobileprovision> IDENTITY=<signing identity> DEVICE=<udid> make install"; exit 1)
	@test -n "$(IDENTITY)" || (echo "usage: PROFILE=<.mobileprovision> IDENTITY=<signing identity> DEVICE=<udid> make install"; exit 1)
	@test -n "$(DEVICE)" || (echo "usage: PROFILE=<.mobileprovision> IDENTITY=<signing identity> DEVICE=<udid> make install"; exit 1)
	GROUP_TAG=$(GROUP_TAG) scripts/resign.sh build/Viber-Unslop.ipa build/Viber-signed.ipa "$(PROFILE)" "$(IDENTITY)" dev.unslop.viber
	rm -rf build/app && mkdir -p build/app
	unzip -q build/Viber-signed.ipa -d build/app
	xcrun devicectl device install app --device "$(DEVICE)" build/app/Payload/Viber.app

clean:
	rm -rf build

.PHONY: all ipa install clean

# Open the settings screen in the iOS Simulator (needs a booted simulator).
SIM_SDK = $(shell xcrun --sdk iphonesimulator --show-sdk-path)

build/swift-sim.o: $(SWIFT_SRC) Sources/Unslop.h
	@mkdir -p build
	$(call swift_obj,arm64-apple-ios$(MIN_IOS)-simulator,$(SIM_SDK),$@)

preview: build/swift-sim.o
	@mkdir -p build/Preview.app
	xcrun -sdk iphonesimulator clang -arch arm64 -fobjc-arc -mios-simulator-version-min=16.4 \
	  -isysroot $(shell xcrun --sdk iphonesimulator --show-sdk-path) -ISources \
	  -framework UIKit -framework Foundation -framework CoreGraphics -framework UniformTypeIdentifiers -framework QuickLook -framework PhotosUI -framework CoreData $(call swift_link,$(SIM_SDK),iphonesimulator) -o build/Preview.app/Preview \
	  Tools/Preview/main.m Sources/*.m build/swift-sim.o
	@printf '%s' '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Preview</string><key>CFBundleIdentifier</key><string>dev.unslop.preview</string><key>CFBundlePackageType</key><string>APPL</string><key>UILaunchScreen</key><dict/></dict></plist>' > build/Preview.app/Info.plist
	codesign -s - --force build/Preview.app
	xcrun simctl install booted build/Preview.app
	xcrun simctl launch booted dev.unslop.preview

.PHONY: preview

# Round-trip test of chat backup/restore in a booted iOS Simulator; prints the result.
test-backup: build/swift-sim.o
	@mkdir -p build/BackupTest.app
	xcrun -sdk iphonesimulator clang -arch arm64 -fobjc-arc -mios-simulator-version-min=16.4 \
	  -isysroot $(shell xcrun --sdk iphonesimulator --show-sdk-path) -ISources \
	  -framework UIKit -framework Foundation -framework CoreGraphics -framework UniformTypeIdentifiers -framework QuickLook -framework PhotosUI -framework CoreData -lsqlite3 \
	  $(call swift_link,$(SIM_SDK),iphonesimulator) \
	  -o build/BackupTest.app/BackupTest Tools/BackupTest/main.m Sources/*.m build/swift-sim.o
	@printf '%s' '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>BackupTest</string><key>CFBundleIdentifier</key><string>dev.unslop.backuptest</string><key>CFBundlePackageType</key><string>APPL</string><key>UILaunchScreen</key><dict/></dict></plist>' > build/BackupTest.app/Info.plist
	codesign -s - --force build/BackupTest.app
	@rm -f /tmp/ubk.txt
	xcrun simctl install booted build/BackupTest.app
	xcrun simctl launch booted dev.unslop.backuptest >/dev/null
	@sleep 6; cat /tmp/ubk.txt

.PHONY: test-backup
