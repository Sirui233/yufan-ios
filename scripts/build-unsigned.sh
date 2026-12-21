#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate
xcodebuild \
  -project YuFan.xcodeproj \
  -scheme YuFan \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build
APP="build/DerivedData/Build/Products/Release-iphoneos/YuFan.app"
rm -rf build/Payload build/YuFan-unsigned.ipa
mkdir -p build/Payload
cp -R "$APP" build/Payload/YuFan.app
(cd build && zip -qry YuFan-unsigned.ipa Payload)
shasum -a 256 build/YuFan-unsigned.ipa
