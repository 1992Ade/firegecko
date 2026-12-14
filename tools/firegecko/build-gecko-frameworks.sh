#!/bin/sh
# Builds GeckoView.framework and the Gecko helper extension (content / GPU
# processes) from browser/Reynard.xcodeproj into build/gecko-frameworks, where
# Firefox's Client target picks them up (see integrate_gecko_xcode.py).
# Needs the Gecko dist (engine/firefox/obj-aarch64-apple-ios/dist).
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
BUILD_DIR="$ROOT_DIR/build/reynard"
OUT_DIR="$ROOT_DIR/build/gecko-frameworks"

xcodebuild build \
	-project "$ROOT_DIR/browser/Reynard.xcodeproj" \
	-target GeckoView \
	-target "Reynard Helper" \
	-sdk iphoneos \
	-arch arm64 \
	-configuration Release \
	-xcconfig "$ROOT_DIR/browser/Configuration/Reynard.xcconfig" \
	SYMROOT="$BUILD_DIR" \
	CODE_SIGNING_ALLOWED=NO \
	CODE_SIGNING_REQUIRED=NO \
	CODE_SIGN_IDENTITY=""

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"
cp -R "$BUILD_DIR/Release-iphoneos/GeckoView.framework" "$OUT_DIR/"
cp -R "$BUILD_DIR/Release-iphoneos/Reynard Helper.appex" "$OUT_DIR/Reynard Helper.appex"
echo "Gecko frameworks in $OUT_DIR"
